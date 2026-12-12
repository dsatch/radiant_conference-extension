# Conference

A Radiant CMS extension that adds conference registration and management to the NZFFA member management system. Our conference extension integrates with Readers using readers groups. Registered readers can subscribe for conference themselves via PxPay or the registrar (conference secretary) can register readers who send in a registration form and pay by other means. This extension provides registration for whole of conference or day options aswell as event choices within any day.
## License

The NZFFA radiant_nzffa_conference-extension source code is released under the MIT license and is copyright (c) 2011-2014 NZFFA.

Created by Benny Degezelle and Dean Satchell. 

## The `rails8` branch

The port to Rails 8 starts on the `rails8` branch, as a new gem, `radiant_conference` (module `RadiantConference`). So far it holds only the conference pricing rules, moved unchanged from `ConferenceSubscriptionsController` into `RadiantConference::CalculatesConferenceLevy` so they can be tested on their own. The one difference is that `Group` is passed in, so the rules run without Rails. The rest of the extension, still the Rails 2.3 code, follows once reader is ported.

Run the tests with `bundle install` and `bundle exec rake`. One test checks that the rules are still identical to the controller's method.
