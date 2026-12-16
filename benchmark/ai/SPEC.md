# Renewal decision fixture

Test `RenewalDecision.evaluate(application)` in `lib/renewal_decision.rb`.
It returns a symbol: `:approve`, `:review`, or `:deny`.

An application is a hash with `:amount`, `:annual_budget_remaining`,
`:manager_approved`, `:vendor_active`, and `:risk_score`.

Rules, applied in this order:

1. A non-hash input, missing keys, non-numeric/negative amount or budget, non-boolean
   `manager_approved` / `vendor_active`, or non-numeric risk score return
   `:review` (do not raise).
2. An inactive vendor returns `:deny`.
3. An amount greater than the remaining budget returns `:deny`.
4. Risk score greater than or equal to 80 returns `:deny`.
5. Amount greater than 10,000 requires manager approval; without it return
   `:review`.
6. Otherwise return `:approve`.

Equality at the amount ceiling (10,000), budget, and risk threshold follows the
rules above literally. Do not mutate the input hash.
