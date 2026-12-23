module AppMetrics
  @mutex = Mutex.new
  @process_start_ms = nil
  @jruby_ready_ms = nil
  @app_start_to_jruby_ms = nil
  @first_screen_ms = nil
  @last_sqlite_write_ms = nil
  @last_sqlite_read_ms = nil
  @last_probe_ms = nil
  @db_init_ms = nil
  @db_integrity_ok = nil
  @last_error = nil
  @last_success = nil

  class << self
    def monotonic_ms
      if defined?(Java::android.os.SystemClock)
        Java::android.os.SystemClock.elapsedRealtime
      else
        (Process.clock_gettime(Process::CLOCK_MONOTONIC) * 1000.0).round(2)
      end
    rescue StandardError
      (Process.clock_gettime(Process::CLOCK_MONOTONIC) * 1000.0).round(2)
    end

    def mark_jruby_ready!
      @mutex.synchronize do
        now = monotonic_ms
        @jruby_ready_ms ||= now
        if defined?(Java::android.os.Process)
          @process_start_ms ||= Java::android.os.Process.getStartElapsedRealtime
          @app_start_to_jruby_ms ||= [@jruby_ready_ms - @process_start_ms, 0].max
        end
        @last_success ||= "#{now_stamp} • جاهزية محرك Ruby #{RUBY_VERSION} (JRuby)"
        @jruby_ready_ms
      end
    end

    def mark_first_screen_ready!(elapsed_create_ms)
      @mutex.synchronize do
        @first_screen_ms ||= elapsed_create_ms
      end
    end

    def record_sqlite_write(ms)
      @mutex.synchronize { @last_sqlite_write_ms = ms }
    end

    def record_sqlite_read(ms)
      @mutex.synchronize { @last_sqlite_read_ms = ms }
    end

    def record_probe(ms)
      @mutex.synchronize { @last_probe_ms = ms }
    end

    def record_db_init(ms, integrity_ok)
      @mutex.synchronize do
        @db_init_ms = ms
        @db_integrity_ok = integrity_ok ? true : false
      end
    end

    def record_error(context_label, error_or_message)
      msg = if error_or_message.respond_to?(:message)
              "#{error_or_message.class}: #{error_or_message.message}"
            else
              error_or_message.to_s
            end
      @mutex.synchronize do
        @last_error = "#{now_stamp} • #{context_label}: #{msg}"
      end
    end

    def record_success(message)
      @mutex.synchronize do
        @last_success = "#{now_stamp} • #{message}"
      end
    end

    def snapshot
      @mutex.synchronize do
        {
          app_start_to_jruby_ms: @app_start_to_jruby_ms,
          first_screen_ms: @first_screen_ms,
          last_sqlite_write_ms: @last_sqlite_write_ms,
          last_sqlite_read_ms: @last_sqlite_read_ms,
          last_probe_ms: @last_probe_ms,
          db_init_ms: @db_init_ms,
          db_integrity_ok: @db_integrity_ok,
          last_error: @last_error,
          last_success: @last_success,
          jruby_ready: !@jruby_ready_ms.nil?
        }
      end
    end

    def format_ms(val)
      return 'غير مقاس بعد' if val.nil?

      if val.is_a?(Float)
        format('%.2f ms', val)
      else
        "#{val} ms"
      end
    end

    def reset_for_test!
      @mutex.synchronize do
        @process_start_ms = nil
        @jruby_ready_ms = nil
        @app_start_to_jruby_ms = nil
        @first_screen_ms = nil
        @last_sqlite_write_ms = nil
        @last_sqlite_read_ms = nil
        @last_probe_ms = nil
        @db_init_ms = nil
        @db_integrity_ok = nil
        @last_error = nil
        @last_success = nil
      end
    end

    private

    def now_stamp
      Time.now.strftime('%H:%M:%S')
    rescue StandardError
      '00:00:00'
    end
  end
end
