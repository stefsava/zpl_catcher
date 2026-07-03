# frozen_string_literal: true

require "time"

module ZplCatcher
  class Retention
    def initialize(configuration, database, storage, logger)
      @configuration = configuration
      @database = database
      @storage = storage
      @logger = logger
    end

    def cleanup!
      jobs = @database.all_jobs_ordered
      max_jobs = @configuration.dig("retention", "max_jobs").to_i
      max_age_days = @configuration.dig("retention", "max_age_days").to_i
      cutoff = Time.now.utc - (max_age_days * 86_400)

      to_delete = []
      to_delete.concat(jobs.drop(max_jobs)) if max_jobs.positive? && jobs.length > max_jobs
      to_delete.concat(jobs.select { |job| Time.parse(job["received_at"]) < cutoff }) if max_age_days.positive?
      to_delete.uniq!(&:uuid)

      to_delete.each { |job| @storage.delete_job(job) }
      @logger.info("cleanup completed deleted=#{to_delete.length}") if to_delete.any?
      to_delete.length
    end

    def start_periodic
      return unless @configuration.dig("retention", "auto_cleanup_enabled")

      cleanup!
      @thread = Thread.new do
        loop do
          sleep 3600
          cleanup!
        rescue StandardError => e
          @logger.error("cleanup failed #{e.class}: #{e.message}")
        end
      end
    end

    def stop
      @thread&.kill
    end
  end
end
