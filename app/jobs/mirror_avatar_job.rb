class MirrorAvatarJob < ApplicationJob
  queue_as :avatars

  sidekiq_options lock: :until_executed, lock_ttl: 1.hour.to_i

  def perform(actor_id)
    actor = Actor.find(actor_id)
    return if actor.avatar.attached? && !avatar_changed?(actor)

    response = Faraday.get(actor.avatar_url)
    return unless response.success?

    actor.avatar.attach(
      io: StringIO.new(response.body),
      filename: "#{actor.github_id}.png",
      content_type: response.headers["content-type"] || "image/png",
      identify: false
    )
    actor.avatar.blob.update_column(
      :metadata,
      actor.avatar.blob.metadata.merge("upstream_etag" => response.headers["etag"])
    )
  end

  private

  def avatar_changed?(actor)
    Faraday.head(actor.avatar_url).headers["etag"] != actor.avatar.blob.metadata["upstream_etag"]
  end
end
