class EventsController < ApplicationController
  def index
    events = PushEvent.recent(params.fetch(:limit, 100).to_i)
    render json: events.as_json(only: %i[github_event_id repo_github_id push_id ref head_sha before_sha occurred_at])
  end

  def show
    event = PushEvent.find_by!(github_event_id: params[:id])
    render json: {
      structured: event.as_json,
      raw: event.raw_event.payload
    }
  end
end
