module PayloadProjector
  module_function

  def project(event)
    payload = event.fetch("payload")
    {
      github_event_id: event.fetch("id"),
      repo_github_id:  event.dig("repo", "id"),
      push_id:         payload.fetch("push_id"),
      ref:             payload.fetch("ref"),
      head_sha:        payload.fetch("head"),
      before_sha:      payload.fetch("before"),
      actor_github_id: event.dig("actor", "id"),
      occurred_at:     Time.iso8601(event.fetch("created_at"))
    }
  end
end
