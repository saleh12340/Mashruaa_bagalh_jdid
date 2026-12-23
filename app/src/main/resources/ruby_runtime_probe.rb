require 'bigdecimal'
require 'app_metrics'

module RubyRuntimeProbe
  module_function

  def jruby_version_string
    if defined?(JRUBY_VERSION)
      JRUBY_VERSION
    elsif defined?(Java::org.jruby.runtime.Constants)
      Java::org.jruby.runtime.Constants::VERSION
    else
      'غير متوفر'
    end
  end

  def android_environment_summary
    if defined?(Java::android.os.Build)
      release = Java::android.os.Build::VERSION::RELEASE
      sdk = Java::android.os.Build::VERSION::SDK_INT
      model = Java::android.os.Build::MODEL
      "Android #{release} (API #{sdk}) • #{model}"
    else
      "JVM / Ruby host (#{RUBY_PLATFORM})"
    end
  end

  def run_all(db_count: nil)
    started = AppMetrics.monotonic_ms
    checks = []

    checks << {
      label: 'تشغيل مفسر Ruby/JRuby',
      passed: RUBY_VERSION.length > 0 && RUBY_ENGINE.length > 0,
      detail: "#{RUBY_ENGINE} #{jruby_version_string} (Ruby #{RUBY_VERSION})"
    }

    sum = BigDecimal('19.99') + BigDecimal('0.01')
    checks << {
      label: 'حسابات BigDecimal ومكتبة Ruby القياسية',
      passed: sum == BigDecimal('20.00'),
      detail: "19.99 + 0.01 = #{sum.to_s('F')}"
    }

    arabic_sample = 'اختبار اللغة العربية واتجاه اليمين إلى اليسار'
    words = arabic_sample.split(' ')
    checks << {
      label: 'معالجة النصوص العربية UTF-8',
      passed: arabic_sample.encoding.name == 'UTF-8' && words.size == 7,
      detail: "#{words.size} كلمات • الترميز: #{arabic_sample.encoding.name}"
    }

    if defined?(Java::android.view.View)
      rtl_const = Java::android.view.View::LAYOUT_DIRECTION_RTL
      checks << {
        label: 'دعم اتجاه RTL الأصلي في Android',
        passed: rtl_const == 1,
        detail: "LAYOUT_DIRECTION_RTL=#{rtl_const}"
      }
    end

    unless db_count.nil?
      checks << {
        label: 'ربط SQLite من Ruby',
        passed: db_count.is_a?(Integer) && db_count >= 0,
        detail: "عدد السجلات الحالية: #{db_count}"
      }
    end

    elapsed = [AppMetrics.monotonic_ms - started, 0].max
    AppMetrics.record_probe(elapsed)

    {
      passed: checks.count { |c| c[:passed] },
      total: checks.size,
      checks: checks,
      elapsed_ms: elapsed
    }
  end
end
