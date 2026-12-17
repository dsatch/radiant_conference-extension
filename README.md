# Conference

A Radiant CMS extension that adds conference registration to the Radiant membership manager extension. It is built on the Reader extension's readers and groups, so a conference is set up in the admin as a tree of groups, and registering puts a reader into those groups.

## How a conference is set up

A conference is a group tree under one top group, the conference group, chosen in the `conference.root_group_id` setting:

- **The conference group** stands for the whole conference. It has the full conference price, and optionally a day registration fee charged when people book by the day instead.
- **Its child groups are the days.** Each has its own price and, optionally, an extra levy that is added to the full conference price.
- **Each day's child groups are that day's options,** such as field trips or dinners. Each has a price and, optionally, an extra levy.

Prices are entered on each group's edit page in the admin, in the conference price fields this extension adds.

## How readers register

- **Online:** a signed-in reader chooses the full conference or individual days, an option for each day, and whether they are coming alone or as a couple. The partner chooses their own options. The levy is worked out from the groups' prices, and the reader pays online through the payment provider the membership manager is set up with (`radiant_windcave` for NZFFA).
- **Through the registrar:** conference registrars, the readers listed in the `registrar_access_reader_ids` field on the conference group's home page, can register any reader. They can record payment by other means or mark a registration as no charge, and look readers up by membership number, name or email.

Once a registration is paid, the reader is added to the groups they registered for. Their registration status shows on their membership details page.

## Sending secretaries on to register a reader for the conference

A group secretary can register a new reader on the membership manager's registration page. While a conference is current, the secretary then goes straight on to the conference's "find a member to register" page, to register that reader for it. Otherwise the secretary comes back to the registration form, to register someone else.

The secretary goes on only when a conference is current and they are one of its registrars, so all four of these must be true. Secretaries can't change settings, groups or the conference page's fields, so an admin sets them up:

1. **The conference group is set.** In the admin's Settings, `conference.root_group_id` holds the id of the conference group, the top group of the conference's group tree.
2. **The conference group has a home page.** On the conference group's edit page in the admin's reader groups, choose the conference's page as its "Group home page". This is the same page whose `registrar_access_reader_ids` field lists the registrars.
3. **That home page is published.** Its status must be Published: a Draft, Reviewed, Scheduled or Hidden page doesn't count.
4. **The secretary is a registrar.** There's no registrar group: registrars are the readers whose reader ids are listed, separated by commas, in a page field named `registrar_access_reader_ids` on that home page (such as `12, 57, 304`). Add the field to the page in the page editor if it isn't there. Only listed readers can open a reader's conference registration from the member search, so a secretary who isn't listed comes back to the registration form instead.

When the conference is over, unpublish its page, or clear its home page or the setting, and secretaries go back to the registration form instead. Taking a reader id off the list does the same for that secretary. If the setting names a group that no longer exists, there's no current conference.

Secretaries are the readers in the membership manager's secretaries group, the `membership.secretary_group_id` setting.

## Integration with the membership manager

The conference extension depends on the membership manager. It uses:

- **Readers and their membership numbers,** to identify who registered.
- **The branch admin pages,** where registrars see the conference group's registrations, with a count that includes partners, and download them as CSV or Excel. A couple's partner has a row of their own.
- **The online payment flow,** for paying the levy.

## Pricing

- **Full conference:** the full price per person, plus the extra levies of the chosen days and options. A partner's options add their own extra levies.
- **By the day:** each chosen day's and option's price, doubled for a couple's days, plus the day registration fee per person.

On the `rails8` branch, these rules live in `RadiantConference::CalculatesConferenceLevy`, with tests.

## The `rails8` branch

The port to Rails 8 starts on the `rails8` branch, as a new gem, `radiant_conference` (module `RadiantConference`). So far it holds only the conference pricing rules, moved unchanged from `ConferenceSubscriptionsController` into `RadiantConference::CalculatesConferenceLevy` so they can be tested on their own. The one difference is that `Group` is passed in, so the rules run without Rails. The rest of the extension, still the Rails 2.3 code, follows once reader is ported.

`RadiantConference::RegistrationExports` holds the registration downloads, moved unchanged: the registrar's CSV and Excel downloads of all registrations, and of one conference group's, from the branch admin pages. A couple's partner gets a row of their own, and the counts include partners. Each gives the rows and file name for a download; writing the file is left to the port. Four quirks in the old downloads are fixed: a partner's row no longer repeats the amount paid in the CSV downloads, a partner's row in the group Excel download lists the partner's own days and options, the group CSV's file name ends in .csv, and showing the registration number for an online payment no longer changes the registration's payment method in memory. Everything else matches the old code.

`RadiantConference::RegistrationStatus` holds a registration's status, moved unchanged: whether it's for a couple, paid, or paid online; whether a reader counts as registered (a paid registration); which conference groups the member and partner have; and the days and options each registered for, in the groups' position order. Some of this was database queries in the old code; it's ported from their conditions. A few old behaviours are kept for now and listed in the code, such as a partner counting as having any group that isn't a day option.

`RadiantConference::OnlinePayment` is paying a registration's levy online, ported from `pay_online` and `payment_finished`, which called Windcave's PxPay 1.0 directly. It now goes through the membership manager's online payment provider, passed in as `gateway`: it starts a payment for the levy with the reference `ConferenceSubscription:id`, takes back only those references, and records the amount paid and when. Once paid, the member joins the registration's conference groups, its day options included, as before. Four changes from the old code:

- The registration is the one the reference names, not the one in the return address, which a background notification doesn't have.
- A payment is recorded only once, because the provider may report it twice; the old code recorded it and joined the groups each time.
- As decided, a registration is marked paid only if the amount paid matches the levy; otherwise it is left for the registrar to look into.
- As decided, the partner's day options are joined too, by the member, as when the registrar records a payment. The old online payment left them out, so an option only the partner chose was missing from the registrar's list and count.

`RadiantConference::RegistrationLists` is who is going to what, read from the registrations rather than from reader groups, as decided. A couple's partner isn't a reader, so their options are joined by the member and a group can't say whose option it is. Now each paid registration says whether the member, the partner or both are in a group: the member in the groups they chose, the partner in the options they chose and in the conference and days with the member. The registrar's list and count for a group come from that, and the group downloads take that list; the receipt lists, under the conference and each day, the member's choices and the partner's choices apart, where the old one listed every option the member's reader was in as "Your choice". Groups are still joined when a registration is paid, for messages and access. Side by side with the old group-based pages, with the groups the registrar's payment path joined, the lists, counts and receipt options match, apart from a registration that isn't a couple but has partner options, whose reader the old pages counted in those groups without listing a row.

`RadiantConference::RegistrationFlow` is what the registration pages do, moved from the registration controller: who the registrars are (the reader ids in the conference group homepage's `registrar_access_reader_ids` field), who may open a registration (its member or a registrar), when a registration paid online can no longer be edited, and what saving one does. Saving works out the levy and the chosen options, marks the registration paid if a paid amount was entered or a registrar chose "no-charge", joins the reader to its groups once it's paid (on an update, after leaving their conference groups), and says where to go next. A test runs the old create and update side by side. These are new. Rails 8 makes the port list the fields each form may set, so, as decided, a member sets only the fields on the member's form, and only on their own registration; a registrar also sets the payment and the member's details. The old pages took any field posted, so a member could post a paid amount and be marked paid without paying, or another reader's id and change their registration. And a blank paid amount counts as none, where the old code stopped with an error. Also as decided: a registration paid online can't be changed by its member, on saving as well as on the edit page, while a registrar can change it (the old edit page asked whether the registration's own member was a registrar, rather than the person editing, and saving wasn't checked, so a member could change their day options after paying without paying any difference); and a group the member and the partner both chose is joined once, where the old code stored two memberships.

`RadiantConference::Receipt` is the conference receipt for a paid registration, ported from the receipt page. The old receipt had NZFFA's name, address, contact details and GST number written in; here they come from the conference's receipt settings (`conference.receipt_name`, `conference.receipt_postal_address`, `conference.receipt_phone`, `conference.receipt_fax`, `conference.receipt_email`, `conference.receipt_website`, `conference.receipt_tax_label`, `conference.receipt_tax_number` and `conference.receipt_logo_url`), each falling back to the membership manager's organisation settings when blank, so a conference run under another name or tax number can say so. NZFFA's conferences have been run by different branches, so its conference GST number can differ from the organisation's and from one conference to the next. The title and the total's label, which named GST, are settings too (`conference.receipt_title`, default "Conference registration receipt", and `conference.receipt_total_label`, default "Total:"), with the hotel and flight labels as before. `Receipt::NZFFA_SETTINGS` holds what NZFFA's old receipt said; its GST number is the last conference's. As decided, the choices come from the registration: under the conference and each day, the member's options as "Your choice:" and the partner's as "Your partner's choice:", where the old receipt listed every option in the reader's groups as "Your choice:". The tax number under the total now reads as at the top ("GST# 76-367-043", where the old receipt also said "GST No. 076-367-043"), and an unpaid registration has no receipt, where the old page stopped with an error. Everything else is unchanged, and a test renders the old receipt side by side.

`RadiantConference::RegistrarPages` is the registrar's pages: all registrations, one conference group's registrants, the email list to paste into BCC, and finding a member to register. As decided, who is listed comes from the registrations, not reader groups: all registrations lists each paid registration in the conference or any of its days, by surname, with a row for a couple's partner, counted two for a couple; a group's page lists the member and the partner each where they are in it. A member search goes straight to a member ID if one is given, and otherwise searches by email if given, else by name, as before; its results now list, for a paid registration, each day followed by the options both the member and the partner chose, where the old page listed the reader's conference groups in no set order. Two smaller changes: a row's Edit link can name the conference group, where the old page took the first conference group in the reader's groups and stopped if there was none; and a search with nothing to find shows no results, where the old page stopped with an error. The views head the member ID column with the organisation's member ID label, not "nzffa id". A test renders the old pages side by side, using the haml gem, which the Gemfile adds for the tests only; they match apart from a registration marked "Couple", which isn't taken as a couple, whose reader the old group pages listed in its partner's groups. As decided, only registrars can open the member search and the email list (`REGISTRARS_ONLY`, with all registrations and deleting a registration, as before): neither old page had a check, so anyone signed in could search every reader by name or email and see their member number and email address, or see every registrant's name and email address. Anyone else is sent to their dashboard with "You do not have registrar access". `invite_path` gives the member search's address to the membership manager's registration page, for a secretary who has just registered someone, but only while there's a current conference (the conference group has a published home page) and the secretary is on its `registrar_access_reader_ids` list. Otherwise the secretary goes back to the registration form; the old registration page always went to the search, which failed without a conference.

Run the tests with `bundle install` and `bundle exec rake`. One test checks that the pricing rules are still identical to the controller's method, another runs the old download code side by side with the new, allowing only for the four fixes, and another runs the old status code side by side.

## License

The source code is released under the MIT license and is copyright (c) 2011-2014 NZFFA.

Created by Benny Degezelle and Dean Satchell.
