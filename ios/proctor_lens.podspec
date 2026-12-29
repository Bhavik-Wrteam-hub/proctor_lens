Pod::Spec.new do |s|
  s.name             = 'proctor_lens'
  s.version          = '0.2.0'
  s.summary          = 'On-device monitoring for exams and other supervised sessions.'
  s.description      = <<-DESC
Reports what happens during a supervised session: faces, objects, a covered
camera, leaving the app, split screen, screen recording and screenshots.
Everything is analysed on the device.
                       DESC
  s.homepage         = 'https://github.com/Bhavik-Wrteam-hub/proctor_lens'
  s.license          = { :file => '../LICENSE' }
  s.author           = 'WRTeam'
  s.source           = { :path => '.' }
  s.source_files     = 'proctor_lens/Sources/proctor_lens/**/*.swift'
  s.resource_bundles = { 'proctor_lens_privacy' => ['proctor_lens/Sources/proctor_lens/PrivacyInfo.xcprivacy'] }
  s.dependency 'Flutter'
  # Google ML Kit asks for this version
  s.platform = :ios, '15.5'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
end
