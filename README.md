# Autotouch V SDK

[![CI](https://github.com/Autotouch-AI/autotouch-v/actions/workflows/ci.yml/badge.svg)](https://github.com/Autotouch-AI/autotouch-v/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Official zero-dependency V client SDK for the [Autotouch AI](https://www.autotouch.ai) REST API.

[Autotouch](https://www.autotouch.ai) is the outbound harness that puts account research, buying signals, verified emails and mobile numbers, multichannel sequences, a parallel dialer (up to 6 lines at once), and a unified inbox in one workspace—so both AI agents and reps work from the full context, whether you automate outreach or keep rep approval in the loop.

- **Zero external dependencies** — built purely on V's standard library (`net.http`, `net.urllib`, `x.json2`, `os`).
- **Full REST API coverage** — auth checks, leads CRUD, scalar-only update guard, contact channel merging, company CRUD, search/filter queries, and canonical bulk deletes.
- **Pluggable HTTP transport** — inject a custom `TransportFn` for fast, deterministic offline tests.
- **Structured errors** — inspect HTTP status codes, raw response bodies, and parsed server messages via `ApiError`.

## Installation

Install with [VPM](https://vpm.vlang.io):

```bash
v install Autotouch-AI.autotouch
```

Or install directly from GitHub:

```bash
v install https://github.com/Autotouch-AI/autotouch-v
```

## Authentication

Generate a scoped Developer API Key in [Autotouch](https://app.autotouch.ai) (**Settings -> Developer API Keys**). See the [Autotouch REST API documentation](https://www.autotouch.ai/docs/api) for scopes (`leads:read`, `leads:write`, `companies:read`, `companies:write`).

Export `AUTOTOUCH_API_KEY` and call `autotouch.from_env()`, or pass a key directly to `autotouch.new_client()`:

```bash
export AUTOTOUCH_API_KEY="your-api-key"
```

```v
module main

import autotouch

fn main() {
	client := autotouch.from_env()!
	auth := client.check_auth()!
	println(auth.prettify_json_str())
}
```

## Quickstart

### Leads

```v
module main

import autotouch
import x.json2

fn main() {
	client := autotouch.from_env()!

	// Create a lead (POST /leads/)
	created := client.create_lead({
		'email':          json2.Any('alex@acme.com')
		'first_name':     json2.Any('Alex')
		'last_name':      json2.Any('Rivera')
		'title':          json2.Any('VP of Sales')
		'company_name':   json2.Any('Acme Corp')
		'company_domain': json2.Any('acme.com')
	})!
	lead_id := created.as_map()['id']!.str()

	// Fetch a lead (GET /leads/{id})
	fetched := client.get_lead(lead_id)!
	println(fetched.prettify_json_str())

	// Update scalar profile fields (PUT /leads/{id})
	_ := client.update_lead(lead_id, {
		'lead_status': json2.Any('qualified')
	})!

	// Merge contact channels (POST /leads/{id}/contact-channels)
	_ := client.add_lead_contact_channels(lead_id, ['alex.rivera@acme.com'], ['+14155550199'])!

	// Search & paginate leads (POST /leads/query)
	results := client.query_leads(search: 'acme.com', limit: 25, include_count: true)!
	println(results.prettify_json_str())

	// Canonical bulk delete (POST /leads/delete)
	_ := client.delete_leads([lead_id])!
}
```

### Companies

```v
company := client.create_company({
	'name':   json2.Any('Acme Corp')
	'domain': json2.Any('acme.com')
})!
company_id := company.as_map()['id']!.str()

_ := client.update_company(company_id, {
	'industry': json2.Any('Software')
})!

matches := client.query_companies(search: 'Acme', limit: 10)!
println(matches.prettify_json_str())

_ := client.delete_companies([company_id])!
```

## Testing

```bash
v test .
v fmt -verify .
```

## Links

- Website: https://www.autotouch.ai
- API Documentation: https://www.autotouch.ai/docs/api
- GitHub Repository: https://github.com/Autotouch-AI/autotouch-v

## License

MIT — see [LICENSE](LICENSE).
