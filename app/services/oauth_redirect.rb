# Accepting any URI would let a crafted link hand the login code to another site.
module OauthRedirect
    def self.allowed?(uri)
        uri.is_a?(String) && allowed_uris.include?(uri)
    end

    def self.allowed_uris
        ENV.fetch("OAUTH_ALLOWED_REDIRECTS", "").split(",").map(&:strip).reject(&:empty?)
    end

    def self.build(uri, **query)
        parsed = URI.parse(uri)
        parsed.query = [ parsed.query, query.compact.to_query ].compact_blank.join("&")
        parsed.to_s
    end
end
