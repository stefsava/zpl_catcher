# frozen_string_literal: true

require "json"
require "thread"
require "time"

module ZplCatcher
  module EventBus
    @mutex = Mutex.new
    @subscribers = []

    class << self
      def subscribe
        queue = Queue.new
        @mutex.synchronize { @subscribers << queue }
        queue
      end

      def unsubscribe(queue)
        @mutex.synchronize { @subscribers.delete(queue) }
      end

      def broadcast(type, data = {})
        event = {
          type: type.to_s,
          data: data,
          at: Time.now.utc.iso8601
        }
        @mutex.synchronize do
          @subscribers.each { |queue| queue << event }
        end
        event
      end

      def subscriber_count
        @mutex.synchronize { @subscribers.length }
      end
    end
  end
end
