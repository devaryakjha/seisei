/// Provider-neutral typed generation contracts, structured output schemas,
/// and provider routing for Dart and Flutter apps.
///
/// Schemas, value patches and wire decoding errors come from the shared
/// `kiso` package and are re-exported here, so one import is enough.
library;

export 'package:kiso/kiso.dart'
    show
        AnyJsonSchema,
        AnyOfSchema,
        BooleanSchema,
        DecodeException,
        Envelope,
        IntegerSchema,
        JsonFormat,
        JsonMap,
        JsonPointer,
        ListSchema,
        NullSchema,
        NumberSchema,
        ObjectSchema,
        Result,
        ResultCode,
        Schema,
        SchemaError,
        StringSchema,
        TaggedSchema,
        ValueOp,
        ValueOpKind,
        applyValueOps,
        diffJson;

export 'src/cancellation.dart';
export 'src/capability.dart';
export 'src/client.dart';
export 'src/error.dart';
export 'src/message.dart';
export 'src/output.dart';
export 'src/provider.dart';
export 'src/request.dart';
export 'src/response.dart';
export 'src/router.dart';
export 'src/run.dart';
export 'src/run_event.dart';
export 'src/schema_annotations.dart';
export 'src/tool.dart';
