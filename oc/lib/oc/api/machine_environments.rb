# frozen_string_literal: true

module OC
  module API
    # See oc/doc/integration/machine_environments.md
    class MachineEnvironments < ::API::Base
      Record = ::OC::Environments::MachineEnvironment

      ENROLLMENT_HEADER = 'HTTP_X_UNFURL_ENROLLMENT_TOKEN'
      CREDENTIAL_HEADER = 'HTTP_X_UNFURL_MACHINE_CREDENTIAL'

      feature_category :continuous_delivery

      helpers do
        def machine_environments
          Record.where(project_id: user_project.id) # rubocop:disable CodeReuse/ActiveRecord -- no association, so that exports leave it out
        end

        def machine_environment
          machine_environments.find_by_name(params[:name]) || not_found!('Machine environment')
        end

        def limit_requests_of(secret)
          check_rate_limit!(:oc_machine_environment, scope: { token: ::Gitlab::CryptoHelper.sha256(secret.to_s) })
        end
      end

      params do
        requires :id, types: [String, Integer], desc: 'ID or URL-encoded path of the project.'
        requires :name, type: String, regexp: Record::NAME_FORMAT, desc: 'Name of the machine environment.'
      end
      resource :projects, requirements: ::API::NAMESPACE_OR_PROJECT_REQUIREMENTS.merge(name: %r{[^/]+}) do
        before do
          authenticate!
          # The same as for CI/CD variables, but access can be ended when those can't be changed,
          # for example because the project is archived
          authorize! request.delete? ? :admin_project : :admin_cicd_variables, user_project
        end

        desc 'Create or update a machine environment' do
          detail 'Stores what a deployed machine fetches. The content cannot be read with this API again.'
          success Entities::MachineEnvironment
          failure [
            { code: 400, message: 'Bad request' }, { code: 403, message: 'Forbidden' },
            { code: 404, message: 'Not found' }
          ]
          tags %w[machine_environments]
        end
        params do
          requires :content, type: String, desc: 'Text for the machine, for example an env file. At most 256 KiB.'
        end
        route_setting :authorization, permissions: :update_variable, boundary_type: :project
        put ':id/oc/machine_environments/:name', urgency: :low do
          record = machine_environments.find_or_initialize_by(name: params[:name]) # rubocop:disable CodeReuse/ActiveRecord -- as above
          render_validation_error!(record) unless record.publish(params[:content])

          present record, with: Entities::MachineEnvironment
        end

        desc 'Retrieve a machine environment' do
          detail 'Says whether a machine enrolled, and which version is stored. Does not include the content.'
          success Entities::MachineEnvironment
          failure [{ code: 403, message: 'Forbidden' }, { code: 404, message: 'Not found' }]
          tags %w[machine_environments]
        end
        route_setting :authorization, permissions: :read_variable, boundary_type: :project
        get ':id/oc/machine_environments/:name', urgency: :low do
          present machine_environment, with: Entities::MachineEnvironment
        end

        desc 'Create an enrollment token for a new machine' do
          detail 'The token works for one machine, for an hour. Returns the same token until a machine uses it.'
          success code: 201
          failure [{ code: 403, message: 'Forbidden' }, { code: 404, message: 'Not found' }]
          tags %w[machine_environments]
        end
        # Whoever has the token can read the content
        route_setting :authorization, permissions: [:read_variable, :update_variable], boundary_type: :project
        post ':id/oc/machine_environments/:name/enrollment_token', urgency: :low do
          record = machine_environment
          header 'Cache-Control', 'private, no-store'

          present({ token: record.issue_enrollment_token!, expires_at: record.enrollment_token_expires_at })
        end

        desc 'Delete a machine environment' do
          detail 'The machine cannot fetch it from then on.'
          success code: 204
          failure [{ code: 403, message: 'Forbidden' }, { code: 404, message: 'Not found' }]
          tags %w[machine_environments]
        end
        route_setting :authorization, permissions: :delete_variable, boundary_type: :project
        delete ':id/oc/machine_environments/:name', urgency: :low do
          destroy_conditionally!(machine_environment)
        end
      end

      namespace :oc do
        desc 'Create a credential for a machine' do
          detail 'The machine sends an enrollment token and a credential that it made: 43 to 128 letters, digits, ' \
            '`-` or `_`. If it does not get the answer, it can try to use the credential.'
          success code: 204
          failure [{ code: 401, message: 'Unauthorized' }, { code: 429, message: 'Too many requests' }]
          tags %w[machine_environments]
        end
        route_setting :authorization, skip_granular_token_authorization: :oc_machine_credential_auth
        post :machine_environment, urgency: :low do
          limit_requests_of(env[ENROLLMENT_HEADER])
          unauthorized! unless Record.enroll(env[ENROLLMENT_HEADER], env[CREDENTIAL_HEADER])

          no_content!
        end

        desc 'Retrieve the content for a machine' do
          detail 'Authenticates the machine by its credential. Supports `If-None-Match`.'
          success code: 200
          failure [{ code: 401, message: 'Unauthorized' }, { code: 429, message: 'Too many requests' }]
          produces ['text/plain']
          tags %w[machine_environments]
        end
        route_setting :authorization, skip_granular_token_authorization: :oc_machine_credential_auth
        get :machine_environment, urgency: :low do
          limit_requests_of(env[CREDENTIAL_HEADER])
          record = Record.for_credential(env[CREDENTIAL_HEADER]) || unauthorized!

          etag = %("#{record.version}")
          header 'ETag', etag
          header 'Cache-Control', 'private, no-store'
          not_modified! if env['HTTP_IF_NONE_MATCH']&.delete_prefix('W/') == etag

          content_type 'text/plain'
          env['api.format'] = :binary
          body record.content
        end
      end
    end
  end
end
