module QueryCounter
	IGNORED = %w[SCHEMA TRANSACTION].freeze

	def count_queries(&block)
		queries = []
		counter = lambda do |*, payload|
			queries << payload[:sql] unless payload[:cached] || IGNORED.include?(payload[:name])
		end
		ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
		queries
	end
end
