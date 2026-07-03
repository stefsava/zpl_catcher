(function () {
  var table = document.getElementById("jobs-table");
  var status = document.getElementById("live-status");

  if (!table || !window.EventSource) {
    if (status) status.dataset.state = "unavailable";
    return;
  }

  var refreshJobs = function () {
    fetch("/dashboard/jobs", { headers: { "Accept": "text/html" } })
      .then(function (response) {
        if (!response.ok) throw new Error("dashboard fragment failed");
        return response.text();
      })
      .then(function (html) {
        var current = document.getElementById("jobs-table");
        if (current) current.outerHTML = html;
      })
      .catch(function () {
        if (status) status.dataset.state = "error";
      });
  };

  var events = new EventSource("/events");
  events.onopen = function () {
    if (status) status.dataset.state = "connected";
  };
  events.onerror = function () {
    if (status) status.dataset.state = "reconnecting";
  };
  events.onmessage = function (message) {
    try {
      var event = JSON.parse(message.data);
      if (event.type !== "ready" && event.type !== "heartbeat") refreshJobs();
    } catch (_error) {
      refreshJobs();
    }
  };
})();
