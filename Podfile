platform :ios, '17.0'

project 'RikkarsiOS.xcodeproj'

use_frameworks! :linkage => :static

target 'RikkarsiOS' do
  pod 'SnapKit', '~> 5.7'
  pod 'WCDB.swift', '~> 2.1'
  
  
  
  
  
  
  
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0'
    end
  end
end
