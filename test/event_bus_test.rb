# frozen_string_literal: true

require_relative "test_helper"

class EventBusTest < Minitest::Test
  def test_broadcast_delivers_event_to_subscriber
    queue = ZplCatcher::EventBus.subscribe

    event = ZplCatcher::EventBus.broadcast("job_received", uuid: "abc")

    assert_equal event, queue.pop
    assert_equal "job_received", event[:type]
    assert_equal({ uuid: "abc" }, event[:data])
  ensure
    ZplCatcher::EventBus.unsubscribe(queue) if queue
  end
end
