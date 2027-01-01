# Conference

A Radiant CMS extension that adds conference registration to the Radiant membership manager extension. It is built on the Reader extension's readers and groups, so a conference is set up in the admin as a tree of groups, and registering puts a reader into those groups.

## Setting up a conference

Open **Readers → Conference** in the admin (administrators only) and choose "Set up a new conference". The guided setup asks about it a step at a time:

1. **The conference:** its name, dates, venue and description.
2. **Days and events.** There's one for each date to begin with, to rename, reorder, remove or add to. A day can have more than one event, such as a dinner.
3. **Choices** for each: everyone does the same, people choose one, or people choose any number. People can also be let say they're not coming to it.
4. **Booking:** the full conference, single days, or both; and whether there are early-bird prices or other prices for non-members.
5. **Prices,** and whether the full conference price covers each choice.
6. **Registrars,** found by name or email address.
7. **The form and receipt:** airport pickups, and another name or tax number for the receipt.
8. **Pages:** the conference's page, a page of links for the registrars and, if wanted, a page for each day that only people registered for it can open.
9. **Check:** a list of everything it will make, with what people would pay.

Answers are kept if you stop. Nothing is made until you agree to the list, and if any of it fails, nothing is saved. New pages are drafts unless you choose to publish them.

A new conference's registration is closed until you choose **Open registration** on the same page. While it's closed, registrars can still register people, and anyone with an unpaid registration can still pay.

**Changing a conference:** "Change this conference" asks the same questions with what's there now, and saves only what you change. It adds groups but never removes any: delete one on the Groups page, which says what goes with it. If people have registered, what they've been asked to pay doesn't change unless their registration is saved again.

**Next year's conference:** "Start from" copies another conference's days, choices, prices and registrars for you to change. Days named after their dates are named again for the new ones. The new conference takes the old one's place on the site; the old one's groups, registrations and pages stay. To clear those, or use the groups again, finish the old one first.

Group names must differ across the site, so one that's taken has the conference's name added, such as "Dinner (Conference 2027)". The form, the receipt and the conference's page leave that off.

### When the conference is over

"Finish this conference", on the same page, closes registration and lists anyone who hasn't paid. It then:

1. **Saves the registrations as a spreadsheet** in Assets, always, titled such as "Conference registrations 2027: Conference 2027", so each year's can be searched for there. It has everyone registered, paid or not, with what they chose and paid, and a second sheet of anyone else in the groups. Only administrators and designers can open it. It's read back before anything else is done, and if that fails, nothing is changed. You can delete it by hand later, but once the registrations are cleared it's the only record.
2. **Does what you choose with the groups:**
   - *Use them again for the next conference.* Everyone is taken out and the registrations are cleared. You can then choose "Set up the next conference in these groups", which fills in last year's days, choices and prices. Blank the name of a day or a choice to leave it out, and its group is deleted.
   - *Keep them, and make new ones for the next conference.* The people, registrations and receipts stay as they are. You can then choose "Set up the next conference in new groups".
   - *Delete them,* and the registrations.
3. **Leaves, unpublishes or deletes the pages you tick.** Those the guided setup made are ticked to begin with; your own aren't.

Clearing or deleting can't be undone, so it asks you to type the conference's name. If any part fails, nothing is changed. Nobody's account is touched.

**Past conferences** lists the others, with their spreadsheets. **Remove** deletes one's groups and registrations, and its pages if you tick them, saving its spreadsheet first if it hasn't been or something has changed. There's no need to delete groups one at a time.

The spreadsheet needs the assets and downloads extensions, which keep it private. Without them it's downloaded instead, before anything can be cleared.

### The conference's page

The page is made with tags that read the groups, so it keeps up with them. They're listed under Available Tags in the page editor, and work on any page:

- `<r:conference id="12">` holds the others. The id is the conference's group; without one it's the current conference.
- `<r:name />`, `<r:description />`, and `<r:details />` for when and where. The dates and venue are the page's `conference_starts`, `conference_ends` and `conference_venue` fields.
- `<r:programme />`, the days and what there is to choose, and `<r:prices />`, a table of prices.
- `<r:if_open>`, `<r:unless_open>` and `<r:register_link />`.
- `<r:registrar_links />`, for the registrars' page.

With the [CKEditor extension](https://github.com/dsatch/radiant-ck_editor_filter-extension), the page editor's **Add from the site** menu has a **Conference** form, which writes these tags for you.

A change can take about five minutes to show on a page.

## How it's stored

A conference is a group tree under one top group, the conference group, chosen as the "Conference group" on the reader settings page (`conference.root_group_id`). It must be a top group, with no parent:

- **The conference group** stands for the whole conference. It has the full conference price, and optionally a day registration fee charged when people book by the day instead.
- **Its child groups are the days.** Each has its own price and, optionally, an extra levy that is added to the full conference price. Choosing the full conference takes in every day, and choosing every day is the full conference.
- **Each day's child groups are that day's options,** such as field trips. Someone going that day chooses one. Each has a price and, optionally, an extra levy.
- **An option's child groups can be ticked in any number** by whoever chose that option. For people to choose any number of a day's workshops, its options are "Attending" and "Not attending", with the workshops below "Attending". The guided setup makes these.

Prices can also be changed on each group's edit page in the admin, in the conference price fields this extension adds.

## How readers register

- **Online:** a signed-in reader chooses the full conference or individual days, an option for each day, and whether they are coming alone or as a couple. The partner chooses their own options. The levy is worked out from the groups' prices, and the reader pays online through the payment provider the membership manager is set up with (`radiant_windcave` for NZFFA).
- **Through the registrar:** conference registrars, the readers listed in the `registrar_access_reader_ids` field on the conference group's home page, can register any reader. They can record payment by other means or mark a registration as no charge, and look readers up by membership number, name or email.

Once a registration is paid, the reader is added to the groups they registered for. Their registration status shows on their account page.

## Sending secretaries on to register a reader for the conference

A group secretary can register a new reader on the membership manager's registration page. While a conference is current, the secretary then goes straight on to the conference's "find a member to register" page, to register that reader for it. Otherwise the secretary comes back to the registration form, to register someone else.

The secretary goes on only when a conference is current and they are one of its registrars, so all four of these must be true. Secretaries can't change settings, groups or the conference page's fields, so an admin sets them up:

1. **The conference group is set,** on the reader settings page.
2. **The conference group has a home page.** On the conference group's edit page in the admin's reader groups, choose the conference's page as its "Group home page". This is the same page whose `registrar_access_reader_ids` field lists the registrars.
3. **That home page is published.** Its status must be Published: a Draft, Reviewed, Scheduled or Hidden page doesn't count.
4. **The secretary is a registrar.** There's no registrar group: registrars are the readers whose reader ids are listed, separated by commas, in a page field named `registrar_access_reader_ids` on that home page (such as `12, 57, 304`). Add the field to the page in the page editor if it isn't there. Only listed readers can open a reader's conference registration from the member search, so a secretary who isn't listed comes back to the registration form instead.

Finishing the conference (see "When the conference is over") ends this. Before that, unpublish its page, or clear its home page or the setting, and secretaries go back to the registration form instead. Taking a reader id off the list does the same for that secretary. If the setting names a group that no longer exists, there's no current conference.

Secretaries are the readers in the membership manager's secretaries group, the `membership.secretary_group_id` setting.

## The registrar's pages

Registrars open these; anyone else is sent to their account page, or shown a page saying they need to be a registrar.

- `/conference_subscriptions` lists every paid registration, with a row of its own for a couple's partner, and downloads them as CSV or Excel.
- `/group_admin/` and a conference group's id lists who is in that group, member and partner each where they are in it, with the same downloads. Every other group's group admin pages stay the membership manager's.
- Each list has a page of email addresses to paste into BCC. It leaves out the placeholder addresses some members have.
- "Find a member" searches by membership number, name or email.
- The registration form for a member also takes their address and phone, the payment method, the amount and the date paid. Registrars can't change a member's email address: members do that themselves, on their account page.

Who is listed, the counts and the receipt all come from the registrations, not from who is in the groups, since a partner isn't a reader. Paying puts the member in the groups they and their partner chose, for messages and access.

## Pricing

- **Full conference:** the full price per person, plus the extra levies of the days and chosen options. A partner's options add their own extra levies.
- **By the day:** each chosen day's price per person, each chosen option's price, and the day registration fee per person.
- **Early-bird prices** go to anyone who registers by the `conference.early_bird_until` date, even if they pay or change their choices later.
- **Non-members' prices** go to anyone who isn't in the membership manager's members group. A partner pays the same as the person registering.

The full conference and each day can have early-bird and non-members' prices; one left blank is the same as the ordinary price. Choices cost the same for everyone.

An extra levy on a day is charged once for a couple, and to people who choose "Not attending". One on an option is charged to each person who chooses it. So for a dinner that costs extra, put the extra levy on "Attending", as the guided setup does.

Prices are whole dollars. The form adds up the total as people choose, and the site works it out again from the groups when they register.

## Paying online

The levy is paid through the membership manager's payment provider (its `membership.payment_provider` setting). A payment is recorded when the member comes back, or from the provider's own notice at `/conference_subscriptions/payment_notification`, whichever is first, and only once. If the amount paid isn't the levy, the registration isn't marked paid, the member is asked to contact the registrar, and the log says so.

Once a registration is paid, by any method, only a registrar can change it.

## Settings

All on the reader extension's settings page, under "Conference":

| Setting | What it does |
| --- | --- |
| `conference.root_group_id` | The conference group. Blank when there's no conference. |
| `conference.registration_open?` | Whether people can register. On unless it's turned off; the guided setup turns it off for a new conference. |
| `conference.book_by_day?` | Whether people can book single days. Off, everyone books the full conference. |
| `conference.early_bird_until` | The last day for early-bird prices, such as 2027-02-01. Blank for none. |
| `conference.non_member_prices?` | Whether non-members' prices are used. |
| `conference.ask_flight_info_for_pickup` | Whether the form asks for an arrival time and flight. |
| `conference.receipt_title`, `conference.receipt_total_label` | The receipt's title and its total's label. |
| `conference.receipt_name`, `_postal_address`, `_phone`, `_fax`, `_email`, `_website`, `_tax_label`, `_tax_number`, `_logo_url` | Who the receipt is from. Each left blank uses the organisation's own, from the membership settings, so a conference run under another name or tax number (such as a GST number) can say so. With no tax number in either place, the receipt shows none, and says "Invoice" rather than "Tax invoice". |
| `conference.receipt_label_hotel`, `conference.receipt_label_flight_pickup` | The receipt's labels for where they're staying and their flight. |

The wording is in `config/locales/en.yml`; a site can change any of it in its own locale file.

## Installing

It needs Radiant on Rails 8, the reader extension and the membership manager:

```ruby
gem "radiant_conference", github: "dsatch/radiant_conference-extension", branch: "rails8"
```

Then copy and run its migrations:

```bash
bin/rails radiant_conference:install:migrations db:migrate
```

If the site has the assets extension, a PDF among the conference page's assets is offered on the account page, as a form to print and post.

With the assets and downloads extensions, a finished conference's spreadsheet is kept in Assets.

### Moving from the Rails 2.3 extension

The `conference_subscriptions` table, the groups' prices, the settings and every address stay as they were. The migrations add only what's missing. The old extension is in `legacy/`, for the tests to compare with.

What's different:

- The partner's own choices are listed as theirs, on the receipt, the lists and the counts.
- What's ticked below an option is each person's own: a partner ticks and pays for theirs, and the receipt, lists and counts show them. The old form had one tick, charged a couple twice for it, and left it off the receipt and lists.
- A member with a registration who opens the new registration page goes on to change that one. Nothing is saved until they register.
- Registering needs at least one choice, and an option for each day that has them. The old page's script asked for the options.
- The "Extra levy" box on a group's page shows the extra levy. It used to show the day registration fee.
- The registrar's date paid is one date box.
- A member can't change a registration once it's paid, however it was paid.
- With no conference set, its pages say so.
- The receipt's organisation, address and tax number come from the settings.

## Tests

```bash
bundle install
bundle exec rake
```

The rules in `lib/radiant_conference` are plain Ruby, and their tests run the old code side by side with the new. `test/rails` tests the pages inside Radiant. They use a temporary SQLite database. To run them on MySQL, make an empty database for each of `rake test` and `rake test:migration` and name it in `TEST_DATABASE_URL`, such as `trilogy://root@127.0.0.1/conference_test`.

## License

The source code is released under the MIT license (see [LICENSE](LICENSE)) and is copyright (c) 2011-2014 NZFFA.

Created by Benny Degezelle and Dean Satchell.
