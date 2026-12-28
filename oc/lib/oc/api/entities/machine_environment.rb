# frozen_string_literal: true

module OC
  module API
    module Entities
      # Never the content: only the machine can read it
      class MachineEnvironment < Grape::Entity
        expose :name, documentation: { type: 'String', example: 'production.my-blog' }
        expose :version, documentation: { type: 'String', desc: 'Changes each time the content is published' }
        expose :updated_at, documentation: { type: 'DateTime', example: '2026-12-28T08:00:00.000Z' }
        expose :enrolled_at, documentation: {
          type: 'DateTime', example: '2026-12-28T08:00:00.000Z',
          desc: 'When a machine used the latest enrollment token. Is `null` if none has.'
        }
      end
    end
  end
end
