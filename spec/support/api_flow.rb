# Drives the API the way a client does: every step is an HTTP request, and the only state carried
# between steps is what the previous responses returned.
module ApiFlow
	def sign_up(name:, email:, password:)
		post "/users", params: { name: name, email: email, password: password }, as: :json
		expect(response).to have_http_status(:created), -> { "signup failed: #{response.body}" }
		response_json
	end

	def log_in(email:, password:)
		post "/session", params: { email: email, password: password }, as: :json
		expect(response).to have_http_status(:created), -> { "login failed: #{response.body}" }
		@access_token = response_json.fetch("access_token")
		response_json
	end

	def api_get(path, params: {})
		get path, params: params, headers: auth_headers
		response_json
	end

	def api_post(path, params: {})
		post path, params: params, headers: auth_headers, as: :json
		response_json
	end

	private

	def auth_headers
		{ "Authorization" => bearer(@access_token) }
	end
end

RSpec.configure do |config|
	config.include ApiFlow, type: :request, file_path: %r{spec/integration}
end
