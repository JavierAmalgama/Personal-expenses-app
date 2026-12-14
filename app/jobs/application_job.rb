class ApplicationJob < ActiveJob::Base
    retry_on ActiveRecord::Deadlocked

    discard_on ActiveRecord::RecordNotFound
end
