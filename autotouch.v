module autotouch

import net.http
import net.urllib
import os
import x.json2

pub const default_base_url = 'https://app.autotouch.ai/api'
pub const sdk_version = '0.1.0'

// HttpRequest describes an outgoing HTTP call made by Client.
pub struct HttpRequest {
pub:
	method  http.Method
	url     string
	headers map[string]string
	body    string
}

// HttpResponse describes the raw HTTP response returned by a TransportFn.
pub struct HttpResponse {
pub:
	status_code int
	body        string
}

// TransportFn allows injecting a custom HTTP transport (for tests or proxies).
pub type TransportFn = fn (req HttpRequest) !HttpResponse

// ApiError represents a non-2xx response from the Autotouch REST API.
pub struct ApiError {
	Error
pub:
	status_code int
	message     string
	raw_body    string
}

pub fn (e ApiError) msg() string {
	if e.status_code == 401 {
		return 'Autotouch API authentication failed (HTTP 401): ${e.message}'
	}
	if e.status_code > 0 {
		return 'Autotouch API request failed (HTTP ${e.status_code}): ${e.message}'
	}
	return 'Autotouch API request failed: ${e.message}'
}

// ClientConfig holds optional configuration overrides for new_client.
@[params]
pub struct ClientConfig {
pub:
	base_url  string
	transport ?TransportFn
}

// QueryParams configures search, filtering, sorting, and cursor pagination.
@[params]
pub struct QueryParams {
pub:
	search                string
	limit                 int
	cursor                string
	include_count         bool
	include_research_data bool
	visible_columns       []string
	filter                map[string]json2.Any
	sort                  []json2.Any
	extra                 map[string]json2.Any
}

// Client is the Autotouch REST API client.
pub struct Client {
pub:
	api_key   string
	base_url  string
	transport ?TransportFn
}

const disallowed_lead_update_fields = [
	'email',
	'phone_number',
	'primary_phone',
	'email_addresses',
	'phone_numbers',
]

// new_client creates an Autotouch API client with the given Developer API Key.
pub fn new_client(api_key string, cfg ClientConfig) !Client {
	trimmed_key := api_key.trim_space()
	if trimmed_key.len == 0 {
		return error('Autotouch API key is required. Pass an API key or set AUTOTOUCH_API_KEY.')
	}

	mut resolved_base := cfg.base_url.trim_space()
	if resolved_base.len == 0 {
		env_base := os.getenv('AUTOTOUCH_BASE_URL').trim_space()
		resolved_base = if env_base.len > 0 { env_base } else { default_base_url }
	}
	resolved_base = resolved_base.trim_right('/')
	if resolved_base.len == 0 {
		return error('Autotouch base_url must not be empty.')
	}

	return Client{
		api_key:   trimmed_key
		base_url:  resolved_base
		transport: cfg.transport
	}
}

// from_env creates a Client using AUTOTOUCH_API_KEY and optional AUTOTOUCH_BASE_URL.
pub fn from_env(cfg ClientConfig) !Client {
	key := os.getenv('AUTOTOUCH_API_KEY')
	return new_client(key, cfg)
}

// request executes an authenticated JSON request against the Autotouch REST API.
pub fn (c &Client) request(method http.Method, path string, body string) !json2.Any {
	clean_path := if path.starts_with('/') { path } else { '/${path}' }
	url := '${c.base_url}${clean_path}'

	mut headers := map[string]string{}
	headers['Authorization'] = 'Bearer ${c.api_key}'
	headers['Accept'] = 'application/json'
	headers['User-Agent'] = 'autotouch-v/${sdk_version}'
	if body.len > 0 {
		headers['Content-Type'] = 'application/json'
	}

	req := HttpRequest{
		method:  method
		url:     url
		headers: headers
		body:    body
	}

	resp := if transport := c.transport {
		transport(req)!
	} else {
		default_transport(req)!
	}

	if resp.status_code < 200 || resp.status_code >= 300 {
		return IError(ApiError{
			status_code: resp.status_code
			message:     extract_error_message(resp.body, resp.status_code)
			raw_body:    resp.body
		})
	}

	trimmed := resp.body.trim_space()
	if trimmed.len == 0 {
		return json2.Any(map[string]json2.Any{})
	}
	return json2.decode[json2.Any](trimmed)!
}

// check_auth verifies the configured Developer API Key and inspects granted scopes (GET /auth/check).
pub fn (c &Client) check_auth() !json2.Any {
	return c.request(.get, '/auth/check', '')
}

// create_lead creates a new lead record (POST /leads/).
pub fn (c &Client) create_lead(payload map[string]json2.Any) !json2.Any {
	return c.request(.post, '/leads/', json2.Any(payload).json_str())
}

// get_lead retrieves a single lead by ID (GET /leads/{id}).
pub fn (c &Client) get_lead(lead_id string) !json2.Any {
	id := require_non_empty_id(lead_id, 'lead_id')!
	return c.request(.get, '/leads/${urllib.path_escape(id)}', '')
}

// update_lead updates scalar profile fields on an existing lead (PUT /leads/{id}).
// Contact channel fields must be added via add_lead_contact_channels.
pub fn (c &Client) update_lead(lead_id string, payload map[string]json2.Any) !json2.Any {
	id := require_non_empty_id(lead_id, 'lead_id')!
	for key, _ in payload {
		if key.to_lower() in disallowed_lead_update_fields {
			return error("Field '${key}' cannot be updated via update_lead; use add_lead_contact_channels instead.")
		}
	}
	return c.request(.put, '/leads/${urllib.path_escape(id)}', json2.Any(payload).json_str())
}

// add_lead_contact_channels merges email addresses or phone numbers onto a lead (POST /leads/{id}/contact-channels).
pub fn (c &Client) add_lead_contact_channels(lead_id string, emails []string, phones []string) !json2.Any {
	id := require_non_empty_id(lead_id, 'lead_id')!
	if emails.len == 0 && phones.len == 0 {
		return error('At least one email or phone number is required.')
	}
	mut body := map[string]json2.Any{}
	if emails.len > 0 {
		mut list := []json2.Any{cap: emails.len}
		for item in emails {
			list << json2.Any(item)
		}
		body['emails'] = json2.Any(list)
	}
	if phones.len > 0 {
		mut list := []json2.Any{cap: phones.len}
		for item in phones {
			list << json2.Any(item)
		}
		body['phones'] = json2.Any(list)
	}
	path := '/leads/${urllib.path_escape(id)}/contact-channels'
	return c.request(.post, path, json2.Any(body).json_str())
}

// query_leads searches, filters, and paginates leads (POST /leads/query).
pub fn (c &Client) query_leads(params QueryParams) !json2.Any {
	body := build_query_payload(params)
	return c.request(.post, '/leads/query', json2.Any(body).json_str())
}

// delete_leads deletes one or more leads by ID using the canonical selection payload (POST /leads/delete).
pub fn (c &Client) delete_leads(lead_ids []string) !json2.Any {
	body := build_delete_payload(lead_ids, 'lead_ids')!
	return c.request(.post, '/leads/delete', json2.Any(body).json_str())
}

// create_company creates a new company record (POST /companies/).
pub fn (c &Client) create_company(payload map[string]json2.Any) !json2.Any {
	return c.request(.post, '/companies/', json2.Any(payload).json_str())
}

// get_company retrieves a single company by ID (GET /companies/{id}).
pub fn (c &Client) get_company(company_id string) !json2.Any {
	id := require_non_empty_id(company_id, 'company_id')!
	return c.request(.get, '/companies/${urllib.path_escape(id)}', '')
}

// update_company updates fields on an existing company (PATCH /companies/{id}).
pub fn (c &Client) update_company(company_id string, payload map[string]json2.Any) !json2.Any {
	id := require_non_empty_id(company_id, 'company_id')!
	return c.request(.patch, '/companies/${urllib.path_escape(id)}', json2.Any(payload).json_str())
}

// query_companies searches, filters, and paginates companies (POST /companies/query).
pub fn (c &Client) query_companies(params QueryParams) !json2.Any {
	body := build_query_payload(params)
	return c.request(.post, '/companies/query', json2.Any(body).json_str())
}

// delete_companies deletes one or more companies by ID using the canonical selection payload (POST /companies/delete).
pub fn (c &Client) delete_companies(company_ids []string) !json2.Any {
	body := build_delete_payload(company_ids, 'company_ids')!
	return c.request(.post, '/companies/delete', json2.Any(body).json_str())
}

fn default_transport(req HttpRequest) !HttpResponse {
	mut header := http.new_header()
	for k, v in req.headers {
		header.add_custom(k, v)!
	}
	resp := http.fetch(http.FetchConfig{
		url:    req.url
		method: req.method
		header: header
		data:   req.body
	})!
	return HttpResponse{
		status_code: resp.status_code
		body:        resp.body
	}
}

fn require_non_empty_id(value string, field_name string) !string {
	trimmed := value.trim_space()
	if trimmed.len == 0 {
		return error('${field_name} must be a non-empty string.')
	}
	return trimmed
}

fn build_query_payload(params QueryParams) map[string]json2.Any {
	mut body := map[string]json2.Any{}
	if params.search.len > 0 {
		body['search'] = json2.Any(params.search)
	}
	if params.limit > 0 {
		body['limit'] = json2.Any(params.limit)
	}
	if params.cursor.len > 0 {
		body['cursor'] = json2.Any(params.cursor)
	}
	if params.include_count {
		body['include_count'] = json2.Any(true)
	}
	if params.include_research_data {
		body['include_research_data'] = json2.Any(true)
	}
	if params.visible_columns.len > 0 {
		mut cols := []json2.Any{cap: params.visible_columns.len}
		for col in params.visible_columns {
			cols << json2.Any(col)
		}
		body['visible_columns'] = json2.Any(cols)
	}
	if params.filter.len > 0 {
		body['filter'] = json2.Any(params.filter)
	}
	if params.sort.len > 0 {
		body['sort'] = json2.Any(params.sort)
	}
	for k, v in params.extra {
		body[k] = v
	}
	return body
}

fn build_delete_payload(ids []string, field_name string) !map[string]json2.Any {
	mut cleaned := []json2.Any{}
	for raw in ids {
		trimmed := raw.trim_space()
		if trimmed.len > 0 {
			cleaned << json2.Any(trimmed)
		}
	}
	if cleaned.len == 0 {
		return error('${field_name} must contain at least one non-empty ID.')
	}
	mut selection := map[string]json2.Any{}
	selection['mode'] = json2.Any('ids')
	selection['ids'] = json2.Any(cleaned)

	mut body := map[string]json2.Any{}
	body['selection'] = json2.Any(selection)
	return body
}

fn extract_error_message(raw_body string, status_code int) string {
	trimmed := raw_body.trim_space()
	if trimmed.len == 0 {
		return 'HTTP ${status_code}'
	}
	parsed := json2.decode[json2.Any](trimmed) or { return trimmed }
	obj := parsed.as_map()
	for key in ['detail', 'message', 'error'] {
		if val := obj[key] {
			text := val.str().trim_space()
			if text.len > 0 {
				return text
			}
		}
	}
	return trimmed
}
