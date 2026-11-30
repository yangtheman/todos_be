require "ipaddr"
require "json"
require "time"
require "sinatra/base"
require "todo/domain/errors"

module Todo
  module Infrastructure
    # HTTP interface. Parses requests, calls the application service, and
    # renders aggregates as JSON. Holds no business rules.
    class HttpApi < Sinatra::Base
      class BadRequest < StandardError; end

      # Return JSON errors instead of Sinatra's HTML pages in every environment.
      set :show_exceptions, false
      set :raise_errors, false
      # Sinatra 4.1+ rejects requests whose Host header is not permitted. Allow
      # local hostnames explicitly so curl against localhost works in any RACK_ENV.
      set :host_authorization, { permitted_hosts: ["localhost", IPAddr.new("127.0.0.1"), IPAddr.new("::1")] }

      # Sinatra::Base.new forwards its arguments here; this is how the service is injected.
      def initialize(app = nil, service:)
        super(app)
        @service = service
      end

      before { content_type :json }

      get "/todos" do
        JSON.generate(@service.list_todos.map { render(it) })
      end

      get "/todos/:id" do
        JSON.generate(render(@service.get_todo(todo_id)))
      end

      post "/todos" do
        body = json_body
        todo = @service.create_todo(
          title: field(body, "title", String),
          description: field(body, "description", String)
        )
        status 201
        JSON.generate(render(todo))
      end

      patch "/todos/:id" do
        id = todo_id
        body = json_body
        todo = @service.update_todo(
          id,
          title: field(body, "title", String),
          description: field(body, "description", String),
          completed: field(body, "completed", TrueClass, FalseClass)
        )
        JSON.generate(render(todo))
      end

      delete "/todos/:id" do
        @service.delete_todo(todo_id)
        halt 204
      end

      error BadRequest, Domain::ValidationError do
        status 400
        error_json(env["sinatra.error"].message)
      end

      error Domain::TodoNotFound do
        status 404
        error_json(env["sinatra.error"].message)
      end

      not_found do
        error_json("not found")
      end

      error StandardError do
        status 500
        error_json("internal server error")
      end

      private

      def render(todo)
        {
          id: todo.id.value,
          title: todo.title.value,
          description: todo.description.value,
          completed: todo.completed?,
          created_at: todo.created_at.utc.iso8601,
          updated_at: todo.updated_at.utc.iso8601
        }
      end

      def error_json(message) = JSON.generate({ error: message })

      def todo_id
        raise BadRequest, "id must be a positive integer" unless params[:id].match?(/\A[1-9]\d*\z/)

        Integer(params[:id], 10)
      end

      def json_body
        body = JSON.parse(request.body.read)
        raise BadRequest, "request body must be a JSON object" unless body.is_a?(Hash)

        body
      rescue JSON::ParserError
        raise BadRequest, "malformed JSON"
      end

      # Returns nil when the key is absent; rejects present values of the wrong type (including null).
      def field(body, key, *types)
        return nil unless body.key?(key)

        value = body[key]
        raise BadRequest, "#{key} has the wrong type" unless types.any? { value.is_a?(it) }

        value
      end
    end
  end
end
