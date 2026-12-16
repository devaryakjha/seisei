Pod::Spec.new do |s|
  s.name             = 'seisei_intents_flutter'
  s.version          = '0.3.0-dev.0'
  s.summary          = 'Flutter runtime bridge for Seisei app actions and generated App Intents.'
  s.description      = <<-DESC
Flutter runtime bridge and Apple-platform headless engine helpers for Seisei app actions and generated App Intents.
                       DESC
  s.homepage         = 'https://github.com/devaryakjha/seisei'
  s.author           = { 'Seisei' => 'dev.jha.arya@gmail.com' }
  s.source           = { :path => '.' }
  s.source_files = 'seisei_intents_flutter/Sources/seisei_intents_flutter/**/*'
  s.dependency 'FlutterMacOS'
  s.platform = :osx, '10.15'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  # Swift 5 language mode, as in Package.swift: Flutter's FlutterMethodNotImplemented
  # is a mutable global that Swift 6 mode rejects.
  s.swift_version = '5.0'
end
