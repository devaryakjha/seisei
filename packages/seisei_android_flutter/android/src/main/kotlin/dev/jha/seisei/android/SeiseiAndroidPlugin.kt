package dev.jha.seisei.android

import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.GenerativeModel
import com.google.mlkit.genai.prompt.ModelPreference
import com.google.mlkit.genai.prompt.ModelReleaseStage
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
import com.google.mlkit.genai.prompt.generationConfig
import com.google.mlkit.genai.prompt.modelConfig
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Bridges seisei_android to Gemini Nano through the ML Kit GenAI Prompt API.
 *
 * Methods: status, warmup, generate, startStream, cancel. Stream events go
 * out on one event channel tagged with their request id; download progress
 * has its own event channel. Errors carry the ML Kit error name as the code.
 */
class SeiseiAndroidPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var streamChannel: EventChannel
    private lateinit var downloadChannel: EventChannel
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val models = mutableMapOf<Pair<Int, Int>, GenerativeModel>()
    private val jobs = mutableMapOf<Int, Job>()
    private var streamSink: EventChannel.EventSink? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val messenger = binding.binaryMessenger
        channel = MethodChannel(messenger, "dev.jha.seisei/seisei_android")
        channel.setMethodCallHandler(this)
        streamChannel = EventChannel(messenger, "dev.jha.seisei/seisei_android/stream")
        streamChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                streamSink = events
            }

            override fun onCancel(arguments: Any?) {
                streamSink = null
            }
        })
        downloadChannel = EventChannel(messenger, "dev.jha.seisei/seisei_android/download")
        downloadChannel.setStreamHandler(DownloadHandler())
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        streamChannel.setStreamHandler(null)
        downloadChannel.setStreamHandler(null)
        scope.cancel()
        models.values.forEach { it.close() }
        models.clear()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> respond(result) { statusName(model(call).checkStatus()) }
            "warmup" -> respond(result) { model(call).warmup(); null }
            "generate" -> {
                val id = call.argument<Int>("requestId")!!
                jobs[id] = respond(result) {
                    try {
                        model(call).generateContent(request(call)).candidates.first().text
                    } finally {
                        jobs.remove(id)
                    }
                }
            }
            "startStream" -> {
                startStream(call)
                result.success(null)
            }
            "cancel" -> {
                jobs.remove(call.argument<Int>("requestId"))?.cancel()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun startStream(call: MethodCall) {
        val id = call.argument<Int>("requestId")!!
        fun send(event: Map<String, Any?>) = streamSink?.success(event + ("requestId" to id))
        jobs[id] = scope.launch {
            try {
                model(call).generateContentStream(request(call)).collect { chunk ->
                    send(mapOf("type" to "chunk", "text" to chunk.candidates.first().text))
                }
                send(mapOf("type" to "done"))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                send(mapOf("type" to "error", "code" to errorName(e), "message" to e.message))
            } finally {
                jobs.remove(id)
            }
        }
    }

    /** Runs [block] on the plugin scope and reports its value or error. */
    private fun respond(result: MethodChannel.Result, block: suspend () -> Any?): Job =
        scope.launch {
            try {
                result.success(block())
            } catch (e: CancellationException) {
                result.error("CANCELLED", "The request was cancelled.", null)
            } catch (e: Exception) {
                result.error(errorName(e), e.message, null)
            }
        }

    /** One model per preference and release stage, closed on detach. */
    private fun model(call: MethodCall): GenerativeModel {
        val preference = when (call.argument<String>("preference")) {
            "fast" -> ModelPreference.FAST
            else -> ModelPreference.FULL
        }
        val stage = when (call.argument<String>("releaseStage")) {
            "preview" -> ModelReleaseStage.PREVIEW
            else -> ModelReleaseStage.STABLE
        }
        return models.getOrPut(preference to stage) {
            Generation.getClient(generationConfig {
                modelConfig = modelConfig {
                    this.preference = preference
                    releaseStage = stage
                }
            })
        }
    }

    private fun request(call: MethodCall) =
        generateContentRequest(TextPart(call.argument<String>("prompt")!!)) {
            call.argument<Double>("temperature")?.let { temperature = it.toFloat() }
            call.argument<Int>("topK")?.let { topK = it }
            call.argument<Int>("seed")?.let { seed = it }
            call.argument<Int>("maxOutputTokens")?.let { maxOutputTokens = it }
        }

    private inner class DownloadHandler : EventChannel.StreamHandler {
        private var job: Job? = null

        override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
            val args = arguments as? Map<*, *> ?: emptyMap<String, Any?>()
            val call = MethodCall("download", args)
            job = scope.launch {
                try {
                    model(call).download().collect { status ->
                        when (status) {
                            is DownloadStatus.DownloadStarted ->
                                events.success(mapOf("type" to "started"))
                            is DownloadStatus.DownloadProgress -> events.success(
                                mapOf("type" to "progress", "bytes" to status.totalBytesDownloaded),
                            )
                            is DownloadStatus.DownloadCompleted -> {
                                events.success(mapOf("type" to "completed"))
                                events.endOfStream()
                            }
                            is DownloadStatus.DownloadFailed ->
                                events.error(errorName(status.e), status.e.message, null)
                        }
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    events.error(errorName(e), e.message, null)
                }
            }
        }

        override fun onCancel(arguments: Any?) {
            job?.cancel()
            job = null
        }
    }

    private companion object {
        fun statusName(status: Int) = when (status) {
            FeatureStatus.AVAILABLE -> "available"
            FeatureStatus.DOWNLOADABLE -> "downloadable"
            FeatureStatus.DOWNLOADING -> "downloading"
            else -> "unavailable"
        }

        /** The ML Kit error name, which the Dart side maps to Seisei errors. */
        fun errorName(e: Exception): String {
            if (e !is GenAiException) return "UNKNOWN"
            return when (e.errorCode) {
                GenAiException.ErrorCode.BUSY -> "BUSY"
                GenAiException.ErrorCode.BACKGROUND_USE_BLOCKED -> "BACKGROUND_USE_BLOCKED"
                GenAiException.ErrorCode.PER_APP_BATTERY_USE_QUOTA_EXCEEDED ->
                    "PER_APP_BATTERY_USE_QUOTA_EXCEEDED"
                GenAiException.ErrorCode.CANCELLED -> "CANCELLED"
                GenAiException.ErrorCode.NOT_AVAILABLE -> "NOT_AVAILABLE"
                GenAiException.ErrorCode.REQUEST_TOO_LARGE -> "REQUEST_TOO_LARGE"
                GenAiException.ErrorCode.NEEDS_SYSTEM_UPDATE -> "NEEDS_SYSTEM_UPDATE"
                GenAiException.ErrorCode.NOT_ENOUGH_DISK_SPACE -> "NOT_ENOUGH_DISK_SPACE"
                else -> "GENAI_${e.errorCode}"
            }
        }
    }
}
