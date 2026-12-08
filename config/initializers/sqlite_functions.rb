require "active_record/connection_adapters/sqlite3_adapter"

ActiveSupport.on_load(:active_record) do
  sqlite_functions = Module.new do
    private

    def configure_connection
      super

      raw_connection.create_function("regexp", 2) do |fn, pattern, expr|
        matcher = Regexp.new(pattern.to_s, Regexp::IGNORECASE)
        fn.result = expr.to_s.match(matcher) ? 1 : 0
      end

      raw_connection.create_function("if", 3) do |fn, c, t, f|
        fn.result = (c == 1) ? t : f
      end

      raw_connection.create_function("confidence_for", 2) do |fn, score, flags|
        fn.result = Comment.confidence_for(score:, flags:).to_f
      end

      raw_connection.create_function("hotness_for", 6) do |fn, score, tags_hotness_mod, link_from_author, comment_points, merged_score, created_at|
        fn.result = Topic.hotness_for(
          score:,
          tags_hotness_mod:,
          link_from_author: link_from_author == 1,
          comment_points:,
          merged_score:,
          created_at: created_at.in_time_zone("UTC")
        )
      end

      raw_connection.create_aggregate("stddev", 1) do
        step do |fn, value|
          next if value.nil?

          fn[:n] ||= 0
          fn[:sum_of_squares] ||= 0
          fn[:sum] ||= 0

          fn[:n] += 1
          fn[:sum_of_squares] += value**2
          fn[:sum] += value
        end

        finalize do |fn|
          fn.result = if fn[:n].nil?
            nil
          else
            Math.sqrt((fn[:sum_of_squares].to_f / fn[:n]) - ((fn[:sum].to_f / fn[:n])**2))
          end
        end
      end
    end
  end

  ActiveSupport.on_load(:active_record_sqlite3adapter) { prepend sqlite_functions }
end
