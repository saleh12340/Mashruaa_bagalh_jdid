# Loaded automatically by org.ruboto.JRubyAdapter during JRuby runtime setup
# on SplashActivity's background thread to keep main UI startup responsive.
require 'app_metrics'

begin
  require 'ui_theme'
  require 'ruby_runtime_probe'
  require 'database_manager'
rescue StandardError => e
  AppMetrics.record_error('environment.rb', e)
end

AppMetrics.mark_jruby_ready!
