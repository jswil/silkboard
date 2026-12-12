## What and why

## How it was tested

## Security checklist

- [ ] New or changed tables have RLS policies and tests in `supabase/tests/`
- [ ] No secrets, tokens or personal data in code, logs or test fixtures
- [ ] User input is validated (client) and constrained (database)
- [ ] Migrations are backward compatible with the currently released app
- [ ] Threat model updated if this adds a new data flow or permission
