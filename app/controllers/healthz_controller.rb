class HealthzController < ApplicationController
  def show
    state = PollState.global
    fresh = state.last_polled_at.present? && state.last_polled_at > 5.minutes.ago
    render json: { last_polled_at: state.last_polled_at, fresh: fresh },
           status: fresh ? :ok : :service_unavailable
  end
end
