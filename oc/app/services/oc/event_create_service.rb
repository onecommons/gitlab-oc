# frozen_string_literal: true

module OC
  module EventCreateService
    # Credits the deployer on their profile; see OC::Event for how it is shown.
    #
    # Inserted like create_record_events rather than through create_event: it
    # runs inside the deployment's transaction, where Event's callbacks and the
    # tracking would reach Redis, and it is dated when the deployment finished.
    def oc_deploy_blueprint(deployment, current_user)
      attributes = parent_attrs(deployment.resource_parent, current_user).merge(
        action: ::Event.actions[:created],
        author_id: ::Gitlab::Auth::Identity.resolve_composite_identity_actor(current_user).id,
        target_id: deployment.id,
        target_type: deployment.class.name,
        created_at: deployment.finished_at,
        updated_at: deployment.finished_at
      )

      ::Event.insert_all([attributes], returning: %w[id])
    end
  end
end
