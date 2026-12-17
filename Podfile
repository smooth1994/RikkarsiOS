platform :ios, '15.0'

project 'RikkarsiOS.xcodeproj'

use_frameworks! :linkage => :static

target 'RikkarsiOS' do
  pod 'SnapKit', '~> 5.7'
  pod 'WCDB.swift', '~> 2.1'
  pod 'IQKeyboardManagerSwift', '~> 8.0'

  target 'RikkarsiOSTests' do
    inherit! :search_paths
  end
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
    end
  end
end
