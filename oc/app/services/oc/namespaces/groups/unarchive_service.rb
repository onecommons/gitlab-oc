# frozen_string_literal: true

module OC
  module Namespaces
    module Groups
      # OC Change -- upstream's GroupArchivedEvent is the same both ways, so the
      # direction is recorded here. Not in publish_events: the
      # namespace_state_propagation_outbox flag defers that to a worker.
      module UnarchiveService
        extend ::Gitlab::Utils::Override

        private

        override :after_unarchive
        def after_unarchive
          super

          ::OC::Projects::CloudmapEvent.record_for_namespace_quietly(
            ::OC::Projects::CloudmapEvent.namespace_snapshot(group), kind: :group_unarchived)
        end
      end
    end
  end
end
