module autotouch

import net.http
import os
import x.json2

fn test_new_client_requires_api_key() {
	if _ := new_client('   ') {
		assert false, 'expected error for empty api key'
	}
}

fn test_new_client_trims_trailing_slash() {
	client := new_client('at_test_key', base_url: 'https://example.autotouch.ai/api///')!
	assert client.api_key == 'at_test_key'
	assert client.base_url == 'https://example.autotouch.ai/api'
}

fn test_from_env_reads_credentials() {
	prev_key := os.getenv('AUTOTOUCH_API_KEY')
	prev_base := os.getenv('AUTOTOUCH_BASE_URL')
	defer {
		os.setenv('AUTOTOUCH_API_KEY', prev_key, true)
		os.setenv('AUTOTOUCH_BASE_URL', prev_base, true)
	}

	os.setenv('AUTOTOUCH_API_KEY', 'at_env_123', true)
	os.setenv('AUTOTOUCH_BASE_URL', 'https://sandbox.autotouch.ai/api/', true)

	client := from_env()!
	assert client.api_key == 'at_env_123'
	assert client.base_url == 'https://sandbox.autotouch.ai/api'
}

fn test_check_auth_sends_bearer_header() {
	mut captured_url := ''
	mut captured_auth := ''
	mut captured_method := http.Method.post

	client := new_client('at_live_secret',
		transport: fn [mut captured_url, mut captured_auth, mut captured_method] (req HttpRequest) !HttpResponse {
			captured_url = req.url
			captured_auth = req.headers['Authorization'] or { '' }
			captured_method = req.method
			return HttpResponse{
				status_code: 200
				body:        '{"ok":true,"scopes":["leads:read","leads:write"]}'
			}
		}
	)!

	res := client.check_auth()!
	assert captured_method == .get
	assert captured_url == '${default_base_url}/auth/check'
	assert captured_auth == 'Bearer at_live_secret'
	assert res.as_map()['ok']!.bool() == true
}

fn test_lead_crud_and_contact_channels() {
	mut last_req := HttpRequest{}

	client := new_client('at_test_key',
		transport: fn [mut last_req] (req HttpRequest) !HttpResponse {
			last_req = req
			return HttpResponse{
				status_code: 200
				body:        '{"id":"lead_42","email":"alex@acme.com"}'
			}
		}
	)!

	// Create lead
	created := client.create_lead({
		'email':      json2.Any('alex@acme.com')
		'first_name': json2.Any('Alex')
	})!
	assert last_req.method == .post
	assert last_req.url == '${default_base_url}/leads/'
	assert last_req.headers['Content-Type'] == 'application/json'
	assert created.as_map()['id']!.str() == 'lead_42'

	// Get lead with URL-escaped ID
	_ := client.get_lead('lead/42')!
	assert last_req.method == .get
	assert last_req.url == '${default_base_url}/leads/lead%2F42'

	// Update scalar fields
	_ := client.update_lead('lead_42', {
		'title': json2.Any('VP of Sales')
	})!
	assert last_req.method == .put
	assert last_req.url == '${default_base_url}/leads/lead_42'

	// Scalar-only guard rejects email updates via update_lead
	if _ := client.update_lead('lead_42', {
		'email': json2.Any('new@acme.com')
	})
	{
		assert false, 'expected update_lead to reject email field'
	}

	// Add contact channels
	_ := client.add_lead_contact_channels('lead_42', ['alex.rivera@acme.com'], ['+14155550199'])!
	assert last_req.method == .post
	assert last_req.url == '${default_base_url}/leads/lead_42/contact-channels'
	decoded := json2.decode[json2.Any](last_req.body)!.as_map()
	assert decoded['emails']!.as_array().len == 1
	assert decoded['phones']!.as_array().len == 1
}

fn test_query_and_canonical_delete_leads() {
	mut last_req := HttpRequest{}

	client := new_client('at_test_key',
		transport: fn [mut last_req] (req HttpRequest) !HttpResponse {
			last_req = req
			return HttpResponse{
				status_code: 200
				body:        '{"items":[],"deleted":2}'
			}
		}
	)!

	_ := client.query_leads(search: 'acme.com', limit: 25, include_count: true)!
	assert last_req.method == .post
	assert last_req.url == '${default_base_url}/leads/query'
	query_body := json2.decode[json2.Any](last_req.body)!.as_map()
	assert query_body['search']!.str() == 'acme.com'
	assert query_body['limit']!.int() == 25
	assert query_body['include_count']!.bool() == true

	_ := client.delete_leads(['lead_1', '  lead_2  '])!
	assert last_req.method == .post
	assert last_req.url == '${default_base_url}/leads/delete'
	del_body := json2.decode[json2.Any](last_req.body)!.as_map()
	selection := del_body['selection']!.as_map()
	assert selection['mode']!.str() == 'ids'
	assert selection['ids']!.as_array().len == 2
}

fn test_company_endpoints() {
	mut last_req := HttpRequest{}

	client := new_client('at_test_key',
		transport: fn [mut last_req] (req HttpRequest) !HttpResponse {
			last_req = req
			return HttpResponse{
				status_code: 200
				body:        '{"id":"comp_9","name":"Acme Corp"}'
			}
		}
	)!

	_ := client.create_company({
		'name':   json2.Any('Acme Corp')
		'domain': json2.Any('acme.com')
	})!
	assert last_req.method == .post
	assert last_req.url == '${default_base_url}/companies/'

	_ := client.get_company('comp_9')!
	assert last_req.method == .get
	assert last_req.url == '${default_base_url}/companies/comp_9'

	_ := client.update_company('comp_9', {
		'industry': json2.Any('Software')
	})!
	assert last_req.method == .patch
	assert last_req.url == '${default_base_url}/companies/comp_9'

	_ := client.query_companies(search: 'Acme', limit: 10)!
	assert last_req.method == .post
	assert last_req.url == '${default_base_url}/companies/query'

	_ := client.delete_companies(['comp_9'])!
	assert last_req.method == .post
	assert last_req.url == '${default_base_url}/companies/delete'
}

fn test_api_error_formatting() {
	client := new_client('bad_key',
		transport: fn (req HttpRequest) !HttpResponse {
			return HttpResponse{
				status_code: 401
				body:        '{"detail":"Invalid API key"}'
			}
		}
	)!

	if _ := client.check_auth() {
		assert false, 'expected ApiError on 401'
	} else {
		assert err.msg().contains('HTTP 401')
		assert err.msg().contains('Invalid API key')
	}
}
