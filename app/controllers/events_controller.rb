class EventsController < ApplicationController
    def index
        render_collection @logged_user.events.order(:name)
    end

    def show
        render_object event
    end

    def create
        render_created @logged_user.events.create!(event_params)
    end

    def update
        event.update!(event_params)
        render_object event
    end

    def destroy
        event.destroy!
        head :no_content
    end

    private

    def event
        @event ||= @logged_user.events.find(params[:id])
    end

    def event_params
        params.permit(:name)
    end
end
