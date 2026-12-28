# frozen_string_literal: true

module OC
  module Projects
    # Clears what the Unfurl server keeps of projects that were deleted, moved, or changed
    # visibility: it can serve a clone without asking GitLab if the project is still there.
    class ClearUnfurlClonesService
      ENDPOINT = '/clear_project_file_cache'
      # The worker runs every minute, and nothing after a path that fails gets done
      MAX_ATTEMPTS = 10
      ATTEMPTS_KEY = 'oc:unfurl_clones:clear_attempts:%s'
      DELETION_SUFFIX =
        %r{-#{::Namespaces::MarkForDeletionBaseService::DELETION_SCHEDULED_PATH_INFIX}-\d+(?=/|\z)}

      def initialize(rows)
        @rows = rows
        @deleted = Set.new
        @changed = Set.new
      end

      # @note False if the server failed, so that the caller tries these rows again
      def execute
        collect_paths
        forced = @deleted - existing(@deleted) - [::OC::UNFURL_CLOUDMAP_PROJECT]

        (@deleted | @changed).all? { |path| clear(path, force: forced.include?(path)) }
      end

      private

      # @note Newest row first, to follow each project back through its earlier paths
      def collect_paths
        paths = current_paths

        @rows.reverse_each do |row|
          case row.kind
          when 'project_deleted'
            # Scheduling the deletion renamed it, or a group above it
            @deleted << row.project_path << row.project_path.gsub(DELETION_SUFFIX, '')
          when 'visibility_changed'
            @changed << row.project_path
          when 'metadata_changed'
            @changed << row.project_path if Array(row.payload['changed']).include?('visibility_level')
            moved(paths, row.project_id, row.payload['old_path'])
          when 'namespace_moved'
            Array(row.payload['project_ids']).each { |id| moved(paths, id, path_before(row, paths[id])) }
          end
        end
      end

      def moved(paths, project_id, old_path)
        return if old_path.blank?

        @changed << old_path
        paths[project_id] = old_path
      end

      def path_before(row, path)
        prefix = "#{row.project_path}/"
        "#{row.payload['old_path']}/#{path.delete_prefix(prefix)}" if path&.start_with?(prefix)
      end

      def current_paths
        ids = @rows.select(&:namespace_moved?).flat_map { |row| Array(row.payload['project_ids']) }.uniq

        ids.each_slice(1_000).with_object({}) do |slice, paths|
          ::Project.id_in(slice).with_route.each { |project| paths[project.id] = project.full_path }
        end
      end

      # @note Another project can have taken the path since, and its unpushed work must stay
      def existing(paths)
        paths.each_slice(1_000).flat_map do |slice|
          ::Project.where_full_path_in(slice).with_route.map(&:full_path)
        end
      end

      def clear(path, force:)
        response = ::Gitlab::HTTP.post(
          "#{::OC::Repositories::UnfurlServer.internal_url}#{ENDPOINT}",
          query: { auth_project: path, force: (true if force) }.compact,
          allow_local_requests: true
        )

        if response.success?
          log_kept(path, response)
          reset_attempts(path)
          return true
        end

        log(path, status: response.code, body: response.body.to_s.truncate(500))
        # Refused, not failed: trying again would hold up every later row
        return true if response.code.between?(400, 499) && response.code != 429

        response.code == 500 && give_up?(path)
      rescue *::Gitlab::HTTP::HTTP_ERRORS => error
        log(path, error_class: error.class.name, error_message: error.message)
        error.is_a?(Net::ReadTimeout) && give_up?(path)
      end

      # @note Only for failures that can be this project's fault. When the server is down, giving up
      #   would leave the files of private projects on it.
      def give_up?(path)
        attempts = with_redis do |redis|
          redis.multi do |multi|
            multi.incr(attempts_key(path))
            multi.expire(attempts_key(path), 1.hour.to_i)
          end.first
        end
        return false if attempts < MAX_ATTEMPTS

        reset_attempts(path)
        ::Gitlab::AppLogger.error(
          message: 'Gave up clearing a project on the Unfurl server, which can still have its files',
          Labkit::Fields::GL_PROJECT_PATH => path, attempts: attempts
        )
        true
      end

      def reset_attempts(path)
        with_redis { |redis| redis.del(attempts_key(path)) }
      end

      def attempts_key(path)
        format(ATTEMPTS_KEY, ::Gitlab::CryptoHelper.sha256(path))
      end

      def with_redis(&block)
        ::Gitlab::Redis::SharedState.with(&block) # rubocop:disable CodeReuse/ActiveRecord -- a Redis pool, not a relation
      end

      # @note It keeps clones with unpushed work, unless forced, and those that git is working in
      def log_kept(path, response)
        parsed = response.parsed_response
        kept = parsed['kept'] if parsed.is_a?(Hash)
        log(path, kept: kept) if kept.present?
      end

      def log(path, **details)
        ::Gitlab::AppLogger.warn(message: 'Unfurl server did not clear a project',
          Labkit::Fields::GL_PROJECT_PATH => path, **details)
      end
    end
  end
end
