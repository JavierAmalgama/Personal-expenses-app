# rubocop:disable all
module Swagger
	def session_definition
		{
			type: 'object',
			properties: {
				access_token: { type: :string },
				access_token_expires_at: { type: :string, format: 'date-time' },
				refresh_token: { type: :string },
				refresh_token_expires_at: { type: :string, format: 'date-time' },
				user: { '$ref': '#/components/schemas/user' }
			},
			required: %i[access_token access_token_expires_at refresh_token refresh_token_expires_at user]
		}
	end
end
