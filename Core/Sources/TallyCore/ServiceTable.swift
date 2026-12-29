/// One service per line: name | kind | statement text | email domains | usual monthly price | manage page
/// Headings set the category. Patterns match whole words, longest first, and
/// punctuation is ignored, so `NETFLIX COM` covers `NETFLIX.COM`. In a row about a kind of
/// business, the companies come after a semicolon, and a slash joins the spellings of one.
let serviceTable = """
# Streaming
Netflix | sub | NETFLIX | netflix.com | 6-28 | www.netflix.com/account
Disney+ | sub | DISNEY PLUS, DISNEYPLUS, DISNEY+ | disneyplus.com | 8-33 | www.disneyplus.com/account
Hulu | sub | HULU, HLU HULUPLUS | hulu.com, hulumail.com | 8-90 | secure.hulu.com/account
HBO Max | sub | =MAX, HBO MAX, HBOMAX, MAX COM, HELP MAX COM, HBO | max.com, hbomax.com | 9-23 | auth.max.com/subscription
Paramount+ | sub | PARAMOUNT PLUS, PARAMOUNT+, PARAMNTPLUS, CBS ALL ACCESS | paramountplus.com | 6-14 | www.paramountplus.com/account
Peacock | sub | PEACOCK, PEACOCKTV | peacocktv.com | 6-17 | www.peacocktv.com/account
Apple TV+ | sub | APPLE TV+, APPLE TV PLUS, APPLE TV | tv.apple.com | 7-13 | apps.apple.com/account/subscriptions
Prime Video | sub | PRIME VIDEO, AMAZON VIDEO, PRIME VIDEO CHANNELS | primevideo.com | 3-20 | www.amazon.com/gp/video/settings
YouTube Premium | sub | YOUTUBEPREMIUM, YOUTUBE PREMIUM, YOUTUBE | youtube.com | 8-23 | www.youtube.com/paid_memberships
YouTube TV | sub | YOUTUBE TV, YOUTUBETV | | 60-95 | tv.youtube.com
Crave | sub | CRAVE, CRAVE TV, CRAVETV | crave.ca | 10-22 | www.crave.ca/account
Crunchyroll | sub | CRUNCHYROLL | crunchyroll.com | 8-16 | www.crunchyroll.com/account/membership
ESPN+ | sub | ESPN PLUS, ESPN+, ESPNPLUS, ESPN | espn.com | 10-30 | plus.espn.com/account
DAZN | sub | DAZN | dazn.com | 15-35 | www.dazn.com/account
fuboTV | sub | FUBOTV, FUBO TV, FUBO | fubo.tv | 30-100 | www.fubo.tv/account
Sling TV | sub | SLING TV, SLINGTV, SLING COM | sling.com | 40-75 | www.sling.com/account
Philo | sub | PHILO | philo.com | 25-33 | www.philo.com/account
Starz | sub | STARZ | starz.com | 5-12 | www.starz.com/account
AMC+ | sub | AMC PLUS, AMC+, AMCPLUS | amcplus.com | 5-10 | www.amcplus.com/account
Shudder | sub | SHUDDER | shudder.com | 6-9 | www.shudder.com/account
MUBI | sub | MUBI | mubi.com | 11-18 | mubi.com/account
Criterion Channel | sub | CRITERION CHANNEL, CRITERIONCHANNEL | criterionchannel.com | 8-11 | www.criterionchannel.com
BritBox | sub | BRITBOX | britbox.com | 8-11 | www.britbox.com/account
Curiosity Stream | sub | CURIOSITYSTREAM, CURIOSITY STREAM | curiositystream.com | 3-10 | curiositystream.com/account
Nebula | sub | NEBULA, NEBULA TV, WATCHNEBULA | nebula.tv | 3-6 | nebula.tv/account
Twitch | sub | TWITCHINTERACTIVE, TWITCH, TWITCH TV | twitch.tv | 5-25 | www.twitch.tv/subscriptions
Plex | sub | PLEX, PLEX INC, PLEXINC | plex.tv | 4-7 | www.plex.tv/account
Discovery+ | sub | DISCOVERY PLUS, DISCOVERYPLUS | discoveryplus.com | 5-10 | www.discoveryplus.com/account
F1 TV | sub | F1 TV, F1TV, FORMULA 1 | formula1.com | 3-11 | account.formula1.com
NBA League Pass | sub | NBA LEAGUE PASS, NBA DIGITAL | nba.com | 8-23 | www.nba.com/account
NFL+ | sub | NFL PLUS, NFL+, NFL DIGITAL | nfl.com | 7-15 | www.nfl.com/account
MLB.TV | sub | MLB TV, MLBTV, MLB ADVANCED MEDIA | mlb.com | 10-30 | www.mlb.com/account
Sportsnet+ | sub | SPORTSNET NOW, SPORTSNET, SPORTSNET+ | sportsnet.ca | 15-35 | www.sportsnetplus.ca
Dropout | sub | DROPOUT, DROPOUT TV | dropout.tv | 5-7 | www.dropout.tv
Vimeo | sub | VIMEO | vimeo.com | 9-75 | vimeo.com/settings/subscription
Regal Unlimited | sub | REGAL UNLIMITED | regmovies.com | 18-24 | www.regmovies.com
AMC Stubs A-List | sub | AMC A LIST, AMC STUBS, AMC ALIST | amctheatres.com | 15-28 | www.amctheatres.com/amcstubs
# Music
Spotify | sub | SPOTIFY | spotify.com | 6-20 | www.spotify.com/account
Apple Music | sub | APPLE MUSIC | | 6-17 | apps.apple.com/account/subscriptions
TIDAL | sub | TIDAL | tidal.com | 6-20 | account.tidal.com
Audible | sub | AUDIBLE | audible.com, audible.ca | 6-23 | www.audible.com/account
Pandora | sub | PANDORA | pandora.com | 5-18 | www.pandora.com/settings
SiriusXM | sub | SIRIUSXM, SIRIUS XM, SXM SIRIUSXM | siriusxm.com, siriusxm.ca | 5-30 | care.siriusxm.com
SoundCloud | sub | SOUNDCLOUD | soundcloud.com | 5-16 | soundcloud.com/you/subscriptions
Qobuz | sub | QOBUZ | qobuz.com | 11-25 | www.qobuz.com
Deezer | sub | DEEZER | deezer.com | 6-20 | www.deezer.com/account
YouTube Music | sub | YOUTUBE MUSIC, YOUTUBEMUSIC | | 8-17 | www.youtube.com/paid_memberships
Amazon Music | sub | AMAZON MUSIC, AMZNMUSIC | | 6-17 | www.amazon.com/music/settings
Splice | sub | SPLICE COM, SPLICE | splice.com | 8-40 | splice.com/account
DistroKid | sub | DISTROKID | distrokid.com | 2-8 | distrokid.com/profile
Pocket Casts | sub | POCKET CASTS, POCKETCASTS | pocketcasts.com | 1-4 | pocketcasts.com
Overcast | sub | OVERCAST | | 1-2 |
# AI
ChatGPT | sub | CHATGPT, CHATGPT SUBSCR, OPENAI CHATGPT, OPENAI | tm.openai.com, openai.com | 8-250 | chatgpt.com/#settings/Subscription
OpenAI API | usage | OPENAI API, OPENAI LLC API | | | platform.openai.com/settings/organization/billing
Claude | sub | CLAUDE AI, CLAUDE, ANTHROPIC, CLAUDE AI SUBSCRIPTION | anthropic.com, claude.com | 17-250 | claude.ai/settings/billing
Anthropic API | usage | ANTHROPIC API, CLAUDE API | | | console.anthropic.com/settings/billing
Gemini | sub | GOOGLE AI PRO, GOOGLE GEMINI, GOOGLE ONE AI | | 15-250 | one.google.com
Perplexity | sub | PERPLEXITY | perplexity.ai | 17-200 | www.perplexity.ai/settings/account
Midjourney | sub | MIDJOURNEY | midjourney.com | 8-120 | www.midjourney.com/account
Cursor | sub | CURSOR, CURSOR AI, ANYSPHERE | cursor.com, cursor.sh | 16-200 | cursor.com/settings
GitHub Copilot | sub | GITHUB COPILOT | | 8-39 | github.com/settings/billing
Grok | sub | GROK, SUPERGROK, XAI, X AI LLC | x.ai, grok.com | 10-300 | grok.com
ElevenLabs | sub | ELEVENLABS, ELEVEN LABS | elevenlabs.io | 5-99 | elevenlabs.io/app/subscription
Runway | sub | RUNWAYML, RUNWAY ML, RUNWAY AI | runwayml.com | 12-95 | app.runwayml.com
Suno | sub | SUNO, SUNO INC | suno.com | 8-30 | suno.com/account
Replit | sub | REPLIT | replit.com | 15-40 | replit.com/account
Lovable | sub | LOVABLE | lovable.dev | 20-100 | lovable.dev/settings
Bolt | sub | BOLT NEW, STACKBLITZ | stackblitz.com | 18-200 | bolt.new
Windsurf | sub | WINDSURF, CODEIUM | windsurf.com, codeium.com | 10-60 | windsurf.com/account
Poe | sub | POE COM, POE QUORA | poe.com | 5-250 | poe.com/settings
Jasper | sub | JASPER AI, JASPER | jasper.ai | 39-69 | app.jasper.ai
Otter | sub | OTTER AI, OTTERAI | otter.ai | 8-30 | otter.ai/account
Wispr Flow | sub | WISPR, WISPR FLOW, WISPRFLOW | wispr.ai, wisprflow.ai | 6-15 | wisprflow.ai
Granola | sub | GRANOLA AI, GRANOLA LABS | granola.ai, granola.so | 10-35 | granola.ai
Raycast | sub | RAYCAST | raycast.com | 8-20 | www.raycast.com/settings
Kagi | sub | KAGI | kagi.com | 5-25 | kagi.com/settings
Greptile | usage | GREPTILE | greptile.com | | app.greptile.com
CodeRabbit | sub | CODERABBIT | coderabbit.ai | 12-48 | app.coderabbit.ai
Warp | sub | WARP DEV, WARP TERMINAL | warp.dev | 12-50 | app.warp.dev
Krea | sub | KREA AI, KREA | krea.ai | 8-60 | www.krea.ai
Higgsfield | sub | HIGGSFIELD | higgsfield.ai | 9-100 | higgsfield.ai
OpenRouter | usage | OPENROUTER | openrouter.ai | | openrouter.ai/credits
Replicate | usage | REPLICATE | replicate.com | | replicate.com/account/billing
# Software
Adobe | sub | ADOBE, ADOBE INC, ADOBE CREATIVE | adobe.com | 10-90 | account.adobe.com/plans
Microsoft 365 | sub | MICROSOFT 365, MICROSOFT 36, MICROSOFT 3, MICROSOFT OFFICE, OFFICE 365, MSFT 365, MICROSOFT SUBSCRIPTION | | 6-22 | account.microsoft.com/services
Microsoft | mixed | MICROSOFT, MSFT, MICROSOFT STORE, MSBILL INFO | microsoft.com | | account.microsoft.com/services
Notion | sub | NOTION, NOTION LABS, NOTION SO | notion.so, makenotion.com | 8-30 | www.notion.so/my-account
Figma | sub | FIGMA | figma.com | 12-90 | www.figma.com/settings
Canva | sub | CANVA | canva.com | 10-30 | www.canva.com/settings/billing
Superhuman | sub | SUPERHUMAN | superhuman.com | 12-40 | mail.superhuman.com
Slack | sub | SLACK | slack.com | 7-300 | slack.com/billing
Zoom | sub | ZOOM US, ZOOM COM, ZOOM VIDEO | zoom.us | 13-25 | zoom.us/billing
GitHub | sub | GITHUB | github.com | 4-25 | github.com/settings/billing
GitLab | sub | GITLAB | gitlab.com | 19-99 | gitlab.com/-/profile/billings
Linear | sub | LINEAR ORBIT, LINEAR APP, LINEAR | linear.app | 8-20 | linear.app/settings/billing
Asana | sub | ASANA | asana.com | 11-31 | app.asana.com
Trello | sub | TRELLO, ATLASSIAN | trello.com, atlassian.com | 5-40 | admin.atlassian.com
Todoist | sub | TODOIST, DOIST | doist.com, todoist.com | 4-8 | todoist.com/app/settings/subscription
TickTick | sub | TICKTICK | ticktick.com | 2-4 | ticktick.com
Things | spend | CULTURED CODE | culturedcode.com | |
Evernote | sub | EVERNOTE | evernote.com | 10-25 | www.evernote.com/Settings.action
Obsidian | sub | OBSIDIAN, OBSIDIAN MD, DYNALIST | obsidian.md | 4-16 | obsidian.md/account
Craft | sub | CRAFT DOCS, LUKI LABS | craft.do | 5-15 | www.craft.do
Bear | sub | SHINY FROG, BEAR PRO | shinyfrog.net | 2-4 | apps.apple.com/account/subscriptions
Airtable | sub | AIRTABLE | airtable.com | 10-54 | airtable.com/account
Setapp | sub | SETAPP, SETAPP MACPAW | setapp.com | 9-25 | my.setapp.com
CleanMyMac | sub | CLEANMYMAC, MACPAW | macpaw.com | 3-10 | my.macpaw.com
Grammarly | sub | GRAMMARLY | grammarly.com | 12-30 | account.grammarly.com/subscription
Zapier | sub | ZAPIER | zapier.com | 20-110 | zapier.com/app/settings/billing
Make | sub | MAKE COM, CELONIS MAKE | make.com | 9-35 | www.make.com
n8n | sub | N8N, PADDLE NET N8N | n8n.io | 20-65 | app.n8n.cloud
Calendly | sub | CALENDLY | calendly.com | 10-20 | calendly.com/app/admin/billing
Loom | sub | LOOM COM, LOOM SUBSCRIPTION, LOOM INC | loom.com | 12-25 | www.loom.com/settings/workspace
Miro | sub | MIRO COM, REALTIMEBOARD | miro.com | 8-20 | miro.com/app/settings
Webflow | sub | WEBFLOW | webflow.com | 14-60 | webflow.com/dashboard/account/billing
Framer | sub | FRAMER, FRAMER COM, FRAMER BV | framer.com | 5-45 | framer.com/account
Squarespace | sub | SQUARESPACE, SQSP | squarespace.com | 12-72 | account.squarespace.com
Wix | sub | WIX COM, WIX | wix.com | 11-60 | manage.wix.com/account/billing
WordPress.com | sub | WORDPRESS, AUTOMATTIC | wordpress.com, automattic.com | 4-45 | wordpress.com/me/purchases
Shopify | sub | SHOPIFY, SHOPIFY COM | shopify.com | 5-400 | admin.shopify.com/settings/billing
Mailchimp | sub | MAILCHIMP, INTUIT MAILCHIMP | mailchimp.com | 13-350 | admin.mailchimp.com/account/billing
Klaviyo | sub | KLAVIYO | klaviyo.com | 20-1000 | www.klaviyo.com/account
Kit | sub | CONVERTKIT, KIT COM | convertkit.com, kit.com | 9-200 | app.kit.com
beehiiv | sub | BEEHIIV | beehiiv.com | 34-110 | app.beehiiv.com
Buffer | sub | BUFFER COM, BUFFER PUBLISH, BUFFER INC | buffer.com | 5-120 | account.buffer.com
Hootsuite | sub | HOOTSUITE | hootsuite.com | 99-250 | hootsuite.com
Intuit QuickBooks | sub | QUICKBOOKS, INTUIT QBOOKS, INTUIT QUICKBOOKS | intuit.com | 15-235 | quickbooks.intuit.com
FreshBooks | sub | FRESHBOOKS | freshbooks.com | 8-65 | my.freshbooks.com
Xero | sub | XERO | xero.com | 15-90 | go.xero.com
JetBrains | sub | JETBRAINS | jetbrains.com | 6-30 | account.jetbrains.com
Sketch | sub | SKETCH COM, SKETCH BV | sketch.com | 10-14 | www.sketch.com/settings
Mobbin | sub | MOBBIN | mobbin.com | 10-16 | mobbin.com
Fantastical | sub | FLEXIBITS, FANTASTICAL | flexibits.com | 3-8 | flexibits.com/account
Carrot Weather | sub | CARROT WEATHER | | 1-5 | apps.apple.com/account/subscriptions
Flighty | sub | FLIGHTY | flighty.com | 4-6 | apps.apple.com/account/subscriptions
FlowDeck | sub | FLOWDECK | flowdeck.studio | 5-20 |
Dub | sub | DUB CO, DUB TECHNOLOGIES | dub.co | 19-90 | app.dub.co
Descript | sub | DESCRIPT | descript.com | 12-65 | web.descript.com
Screen Studio | sub | SCREEN STUDIO, SCREENSTUDIO | screen.studio | 7-30 | screen.studio
CapCut | sub | CAPCUT, BYTEDANCE CAPCUT | capcut.com | 8-20 | www.capcut.com
Readwise | sub | READWISE | readwise.io | 5-13 | readwise.io/account
Matter | sub | GETMATTER, MATTER READER | getmatter.com | 5-8 |
Typeform | sub | TYPEFORM | typeform.com | 25-99 | admin.typeform.com
DocuSign | sub | DOCUSIGN | docusign.com, docusign.net | 10-65 | account.docusign.com
Dropbox Sign | sub | HELLOSIGN, DROPBOX SIGN | hellosign.com | 15-25 | app.hellosign.com
Parallels | sub | PARALLELS | parallels.com | 8-13 | my.parallels.com
CleanShot | sub | CLEANSHOT | cleanshot.com | 8-10 | cleanshot.com
Ahrefs | sub | AHREFS | ahrefs.com | 29-450 | app.ahrefs.com
Semrush | sub | SEMRUSH | semrush.com | 119-500 | www.semrush.com/accounts/subscription-info
# Cloud & hosting
Convex | sub | CONVEX, CONVEX DEV | convex.dev | 0.5-100 | dashboard.convex.dev
Twilio | usage | TWILIO | twilio.com | | console.twilio.com
SendGrid | usage | SENDGRID, TWILIO SENDGRID | sendgrid.com | | app.sendgrid.com
Resend | sub | RESEND, RESEND COM | resend.com | 20-90 | resend.com/settings/billing
PlanetScale | sub | PLANETSCALE | planetscale.com | 5-60 | app.planetscale.com
iCloud+ | sub | ICLOUD, ICLOUD+ | | 0.99-60 | support.apple.com/en-us/118429
Google One | sub | GOOGLE ONE, GOOGLE STORAGE, GOOGLE GOOGLE ONE | | 2-20 | one.google.com
Google Workspace | sub | GOOGLE WORKSPACE, GOOGLE GSUITE, GSUITE, GOOGLE SVCS, GOOGLE GOOGLE SVCS, GOOGLE WORKSP, WORKSPACE | | 6-200 | admin.google.com
Google Cloud | usage | GOOGLE CLOUD | | | console.cloud.google.com/billing
Dropbox | sub | DROPBOX | dropbox.com, dropboxmail.com | 10-30 | www.dropbox.com/account/plan
Box | sub | BOX COM, BOX INC | box.com | 5-50 | app.box.com/account
Backblaze | sub | BACKBLAZE | backblaze.com | 5-12 | secure.backblaze.com
AWS | usage | AWS, AMAZON WEB SERVICES, AWS EMEA | aws.amazon.com | | console.aws.amazon.com/billing
Vercel | sub | VERCEL | vercel.com | 20-300 | vercel.com/account/billing
Netlify | sub | NETLIFY | netlify.com | 9-99 | app.netlify.com
Cloudflare | mixed | CLOUDFLARE | cloudflare.com | 5-25 | dash.cloudflare.com
DigitalOcean | usage | DIGITALOCEAN | digitalocean.com | | cloud.digitalocean.com/account/billing
Heroku | usage | HEROKU | heroku.com | | dashboard.heroku.com/account/billing
Render | usage | RENDER COM | render.com | | dashboard.render.com
Railway | sub | RAILWAY CORP, RAILWAY APP | railway.app, railway.com | 5-40 | railway.com/account/billing
Fly.io | usage | FLY IO | fly.io | | fly.io/dashboard
Supabase | sub | SUPABASE | supabase.com, supabase.io | 25-200 | supabase.com/dashboard
Neon | sub | NEON TECH, NEON INC | neon.tech | 5-70 | console.neon.tech
Hetzner | usage | HETZNER | hetzner.com | | accounts.hetzner.com
Hostinger | sub | HOSTINGER | hostinger.com | 3-20 | hpanel.hostinger.com
Bluehost | sub | BLUEHOST | bluehost.com | 3-30 | www.bluehost.com
SiteGround | sub | SITEGROUND | siteground.com | 3-45 | my.siteground.com
GoDaddy | mixed | GODADDY, DNH GODADDY | godaddy.com | 1-25 | account.godaddy.com/products
Namecheap | mixed | NAMECHEAP, NAME CHEAP | namecheap.com | 1-10 | ap.www.namecheap.com
Porkbun | mixed | PORKBUN | porkbun.com | 1-10 | porkbun.com/account
Sentry | sub | SENTRY IO, FUNCTIONAL SOFTWARE | sentry.io | 26-90 | sentry.io/settings/billing
RevenueCat | usage | REVENUECAT | revenuecat.com | | app.revenuecat.com
Expo | sub | EXPO DEV, 650 INDUSTRIES | expo.dev | 19-99 | expo.dev/settings/billing
Apple Developer Program | sub | APPLE DEVELOPER, APPLE DEVELOPER PROGRAM | | 8-9 | developer.apple.com/account
# Security
1Password | sub | 1PASSWORD, AGILEBITS | 1password.com, agilebits.com | 3-10 | my.1password.com/billing
Bitwarden | sub | BITWARDEN | bitwarden.com | 0.8-5 | vault.bitwarden.com
LastPass | sub | LASTPASS | lastpass.com | 3-7 | lastpass.com
Dashlane | sub | DASHLANE | dashlane.com | 5-9 | app.dashlane.com
NordVPN | sub | NORDVPN, NORD VPN, NORDSEC, NORDVPN COM | nordvpn.com, nordaccount.com | 3-16 | my.nordaccount.com
ExpressVPN | sub | EXPRESSVPN, EXPRESS VPN | expressvpn.com | 5-14 | www.expressvpn.com/subscriptions
Surfshark | sub | SURFSHARK | surfshark.com | 2-16 | my.surfshark.com
Mullvad | sub | MULLVAD | mullvad.net | 5-6 | mullvad.net/account
Proton | sub | PROTON, PROTON AG, PROTONMAIL, PROTON MAIL | proton.me, protonmail.com | 4-35 | account.proton.me
Fastmail | sub | FASTMAIL | fastmail.com, messagingengine.com | 3-14 | app.fastmail.com/settings
HEY | sub | HEY COM, 37SIGNALS | hey.com | 8-20 | app.hey.com
Basecamp | sub | BASECAMP, 37SIGNALS BASECAMP | basecamp.com | 15-349 | launchpad.37signals.com
DeleteMe | sub | DELETEME, ABINE, JOINDELETEME | joindeleteme.com | 9-15 | joindeleteme.com
Aura | sub | AURA COM, AURA SUB | aura.com | 10-40 | my.aura.com
LifeLock | sub | LIFELOCK, NORTON LIFELOCK, NORTONLIFELOCK | lifelock.com | 3-35 | my.norton.com
Norton | sub | NORTON, NORTON 360 | norton.com | 3-35 | my.norton.com
McAfee | sub | MCAFEE | mcafee.com | 3-15 | home.mcafee.com
Malwarebytes | sub | MALWAREBYTES | malwarebytes.com | 3-10 | my.malwarebytes.com
SimpliSafe | sub | SIMPLISAFE | simplisafe.com | 10-50 | webapp.simplisafe.com
Ring | sub | RING PROTECT, RING PLUS, RING BASIC, RING YEARLY, RING COM | ring.com | 4-20 | account.ring.com
Nest Aware | sub | NEST AWARE, GOOGLE NEST | | 8-15 | store.google.com
ADT | bill | ADT SECURITY, ADT | adt.com | 25-70 | www.myadt.com
Tailscale | sub | TAILSCALE | tailscale.com | 5-20 | login.tailscale.com
# News & reading
New York Times | sub | NYTIMES, NEW YORK TIMES, NYT, D J NYTIMES, THE NEW YORK TIMES | nytimes.com | 4-30 | myaccount.nytimes.com
The Athletic | sub | THE ATHLETIC, THEATHLETIC | theathletic.com | 2-10 | theathletic.com/settings
Wall Street Journal | sub | WSJ, D J WALL ST JOURNAL, DOW JONES, D J WSJ, WALL ST JOURNAL | wsj.com, dowjones.com | 4-45 | customercenter.wsj.com
Washington Post | sub | WASHINGTON POST, WASHPOST, WP COMPANY | washingtonpost.com | 4-15 | www.washingtonpost.com/my-post
The Economist | sub | ECONOMIST | economist.com | 15-35 | myaccount.economist.com
Financial Times | sub | FINANCIAL TIMES, FT COM | ft.com | 30-80 | www.ft.com/myaccount
The Atlantic | sub | THE ATLANTIC, ATLANTIC MONTHLY | theatlantic.com | 6-12 | accounts.theatlantic.com
The New Yorker | sub | NEW YORKER, CONDE NAST, CONDENAST | newyorker.com, condenast.com | 1-18 | www.newyorker.com/account
Bloomberg | sub | BLOOMBERG | bloomberg.com, bloombergsupport.com | 10-45 | www.bloomberg.com/portal/subscriptions
The Globe and Mail | sub | GLOBE AND MAIL, GLOBEANDMAIL | globeandmail.com | 5-35 | www.theglobeandmail.com/account
The Guardian | sub | THE GUARDIAN, GUARDIAN NEWS | theguardian.com | 5-25 | manage.theguardian.com
Los Angeles Times | sub | LA TIMES, LOS ANGELES TIMES, LATIMES | latimes.com | 4-20 | membership.latimes.com
Medium | sub | MEDIUM COM, MEDIUM MONTHLY, MEDIUM ANNUAL, MEDIUM CORP | medium.com | 5-15 | medium.com/me/settings/membership
Substack | sub | SUBSTACK | substack.com | 5-30 | substack.com/settings
Apple News+ | sub | APPLE NEWS | | 10-13 | apps.apple.com/account/subscriptions
Kindle Unlimited | sub | KINDLE UNLTD, KINDLE UNLIMITED, KINDLE UNLTD AMZN | | 10-12 | www.amazon.com/kindle-dbs/ku
Scribd | sub | SCRIBD, EVERAND | scribd.com, everand.com | 10-13 | www.scribd.com/account-settings
Libro.fm | sub | LIBRO FM | libro.fm | 14-16 | libro.fm/membership
Blinkist | sub | BLINKIST | blinkist.com | 7-16 | www.blinkist.com
The Information | sub | THE INFORMATION | theinformation.com | 30-45 | www.theinformation.com
Stratechery | sub | STRATECHERY, PASSPORT ONLINE | stratechery.com | 12-15 | stratechery.passport.online
The Verge | sub | THE VERGE, VOX MEDIA | theverge.com, voxmedia.com | 4-8 | www.theverge.com
Wired | sub | WIRED COM, WIRED | wired.com | 1-6 | www.wired.com/account
Consumer Reports | sub | CONSUMER REPORTS, CONSUMERREPORTS | consumerreports.org | 3-10 | www.consumerreports.org
# Creators
Patreon | sub | PATREON | patreon.com | 1-60 | www.patreon.com/settings/memberships
OnlyFans | sub | ONLYFANS, OF COM | onlyfans.com | 5-50 | onlyfans.com
Discord Nitro | sub | DISCORD, DISCORD NITRO | discord.com, discordapp.com | 3-10 | discord.com/settings/subscriptions
X Premium | sub | =X, X CORP, TWITTER, X CORP PAID FEATURES, TWITTER ONLINE, X COM PAID | x.com, twitter.com | 3-45 | x.com/settings/subscriptions
Reddit Premium | sub | REDDIT | reddit.com | 6-8 | www.reddit.com/premium
Snapchat+ | sub | SNAPCHAT, SNAP PLUS | snapchat.com | 4-16 | accounts.snapchat.com
Meta Verified | sub | META VERIFIED, META PLATFORMS | | 12-20 | accountscenter.facebook.com
LinkedIn Premium | sub | LINKEDIN, LINKEDIN PRE, LNKD | linkedin.com | 20-170 | www.linkedin.com/mypreferences/d/manage-premium
Skool | sub | SKOOL COM, SKOOL | skool.com | 9-100 | www.skool.com/settings
Ko-fi | mixed | KO FI, KOFI | ko-fi.com | 3-20 | ko-fi.com
Buy Me a Coffee | mixed | BUYMEACOFFEE, BUY ME A COFFEE | buymeacoffee.com | 3-20 | buymeacoffee.com
# Gaming
Xbox Game Pass | sub | XBOX GAME PASS, GAME PASS, XBOX, MICROSOFT XBOX, MICROSOFT GAME PASS | xbox.com | 10-31 | account.microsoft.com/services
PlayStation Plus | sub | PLAYSTATION PLUS, PLAYSTATIONPLUS, PS PLUS | | 7-19 | store.playstation.com
PlayStation | mixed | PLAYSTATION, PLAYSTATIONNETWORK, SONY PLAYSTATION | playstation.com, sonyentertainmentnetwork.com | | store.playstation.com
Nintendo Switch Online | sub | NINTENDO SWITCH ONLINE, NINTENDO ONLINE | | 2-7 | accounts.nintendo.com
Nintendo | mixed | NINTENDO | nintendo.com, nintendo.net | | accounts.nintendo.com
Steam | spend | STEAM, STEAMGAMES, STEAM PURCHASE, STEAMPOWERED | steampowered.com | |
Epic Games | mixed | EPIC GAMES, EPICGAMES | epicgames.com | 10-13 | www.epicgames.com/account
EA Play | sub | EA PLAY, ELECTRONIC ARTS, EA SWISS | ea.com | 5-17 | myaccount.ea.com
Ubisoft+ | sub | UBISOFT PLUS, UBISOFT+ | ubisoft.com | 8-18 | store.ubisoft.com
Roblox | mixed | ROBLOX | roblox.com | 5-23 | www.roblox.com/my/account
GeForce NOW | sub | GEFORCE NOW, NVIDIA GEFORCE | nvidia.com | 10-20 | www.nvidia.com/account
Blizzard | mixed | BLIZZARD, BLIZZARD ENT, BATTLE NET | blizzard.com, battle.net | 13-16 | account.battle.net/overview
Chess.com | sub | CHESS COM, CHESSCOM | chess.com | 4-17 | www.chess.com/settings/membership
Apple Arcade | sub | APPLE ARCADE | | 5-9 | apps.apple.com/account/subscriptions
FantasyPros | sub | FANTASYPROS | fantasypros.com | 4-16 | www.fantasypros.com/accounts
# Bundles
Amazon Prime | sub | AMAZON PRIME, AMAZON PRIME CONS, AMZN PRIME, PRIME MEMBER, AMAZONPRIME, AMAZON PRIME PMTS, AMAZON CA PRIME, AMAZON DIGITAL PRIME | | 7-15 | www.amazon.com/mc
Apple One | sub | APPLE ONE | | 19-40 | apps.apple.com/account/subscriptions
Walmart+ | sub | WALMART PLUS, WALMART+, WALMART MEMBERSHIP, WMT PLUS, W+ | | 8-13 | www.walmart.com/plus
Costco membership | sub | COSTCO MEMBERSHIP, COSTCO ANNUAL RENEWAL, COSTCO RENEWAL, COSTCO MEMBER | | 5-11 | www.costco.com
Sam's Club membership | sub | SAMS CLUB MEMBERSHIP, SAMS MEMBERSHIP, SAMSCLUB RENEWAL | | 4-10 | www.samsclub.com
Uber One | sub | UBER ONE, UBER ONE MEMBERSHIP, UBER PASS | | 8-10 | account.uber.com
DashPass | sub | DASHPASS, DOORDASH DASHPASS, DD DASHPASS | | 8-10 | www.doordash.com/consumer/membership
Instacart+ | sub | INSTACART PLUS, INSTACART+, INSTACART SUBSCRIP, INSTACART EXPRESS, INSTACART MEMBERSHIP | | 8-10 | www.instacart.com/store/account/instacart-plus
Grubhub+ | sub | GRUBHUB PLUS, GRUBHUB+ | | 8-10 | www.grubhub.com/plus
Lyft Pink | sub | LYFT PINK | | 9-20 | www.lyft.com/pink
Thrive Market | mixed | THRIVE MARKET | thrivemarket.com | 5-12 | thrivemarket.com
# Fitness
~Gym | mixed | GYM, FITNESS, CROSSFIT, PILATES, YOGA, BARRE, JIU JITSU, MARTIAL ARTS, KARATE, CLIMBING, BOULDERING, ATHLETIC CLUB, HEALTH CLUB, RACQUET CLUB, SWIM SCHOOL | | 15-300 |
Peloton | sub | PELOTON | onepeloton.com | 13-50 | www.onepeloton.com/mypreferences/subscriptions
Strava | sub | STRAVA | strava.com | 6-12 | www.strava.com/account
WHOOP | sub | WHOOP | whoop.com | 16-31 | app.whoop.com
Oura | sub | OURA, OURARING, OURA RING | ouraring.com | 5-7 | membership.ouraring.com
Apple Fitness+ | sub | APPLE FITNESS | | 7-10 | apps.apple.com/account/subscriptions
Fitbit Premium | sub | FITBIT | fitbit.com | 7-10 | www.fitbit.com/settings
Planet Fitness | sub | PLANET FITNESS, PLANET FIT, PF PLANET FITNESS | planetfitness.com | 10-30 | www.planetfitness.com/my-account
LA Fitness | sub | LA FITNESS, FITNESS INTL, LAFITNESS | lafitness.com | 30-60 | www.lafitness.com
Equinox | sub | EQUINOX | equinox.com | 180-400 | www.equinox.com
24 Hour Fitness | sub | 24 HOUR FITNESS, 24HOURFITNESS | 24hourfitness.com | 30-60 | www.24hourfitness.com
Gold's Gym | sub | GOLDS GYM, GOLD S GYM | goldsgym.com | 20-60 | www.goldsgym.com
Anytime Fitness | sub | ANYTIME FITNESS, ANYTIMEFITNESS | anytimefitness.com | 35-60 | www.anytimefitness.com
GoodLife Fitness | sub | GOODLIFE FITNESS, GOODLIFE CLUBS, GOODLIFE | goodlifefitness.com | 25-90 | www.goodlifefitness.com
Orangetheory | sub | ORANGETHEORY, ORANGE THEORY, OTF | orangetheory.com | 59-190 | www.orangetheory.com
Crunch Fitness | sub | CRUNCH FITNESS, CRUNCH FIT | crunch.com | 10-40 | www.crunch.com
YMCA | sub | YMCA | | 20-120 |
ClassPass | sub | CLASSPASS | classpass.com | 15-200 | classpass.com/account
Life Time | sub | LIFE TIME, LIFETIME FITNESS, LIFE TIME FITNESS | lifetime.life, lt.life | 100-300 | my.lifetime.life
EoS Fitness | sub | EOS FITNESS | eosfitness.com | 10-40 | eosfitness.com
VASA Fitness | sub | VASA FITNESS | vasafitness.com | 10-40 | vasafitness.com
AllTrails | sub | ALLTRAILS | alltrails.com | 2-7 | www.alltrails.com/account
MyFitnessPal | sub | MYFITNESSPAL | myfitnesspal.com | 5-20 | www.myfitnesspal.com/account
TrainingPeaks | sub | TRAININGPEAKS | trainingpeaks.com | 8-20 | home.trainingpeaks.com
Zwift | sub | ZWIFT | zwift.com | 15-20 | www.zwift.com/settings/billing
Future | sub | FUTURE FIT, FUTURE RESEARCH FITNESS | future.co | 99-200 | future.co
# Health & wellbeing
Headspace | sub | HEADSPACE | headspace.com | 6-13 | www.headspace.com/subscription
Calm | sub | CALM COM, CALM APP, CALM | calm.com | 5-17 | www.calm.com
BetterHelp | sub | BETTERHELP, BETTER HELP | betterhelp.com | 240-400 | www.betterhelp.com
Hims | sub | HIMS INC, HIMS, FORHIMS | forhims.com | 15-300 | www.forhims.com
Hers | sub | FORHERS, HERS INC | forhers.com | 15-300 | www.forhers.com
Ro | sub | RO HEALTH, ROMAN HEALTH, RO CO | ro.co | 15-300 | ro.co
Noom | sub | NOOM | noom.com | 17-70 | www.noom.com
WeightWatchers | sub | WEIGHTWATCHERS, WW INTERNATIONAL, WEIGHT WATCHERS | weightwatchers.com, ww.com | 10-45 | www.weightwatchers.com
Function Health | sub | FUNCTION HEALTH | functionhealth.com | 30-45 | my.functionhealth.com
One Medical | sub | ONE MEDICAL, ONEMEDICAL | onemedical.com | 8-17 | app.onemedical.com
Yuka | sub | YUKA | yuka.io | 1-2 | apps.apple.com/account/subscriptions
Flo | sub | FLO HEALTH, FLO PREMIUM | flo.health | 3-12 | flo.health
AG1 | sub | ATHLETIC GREENS, AG1, DRINKAG1 | drinkag1.com, athleticgreens.com | 79-110 | drinkag1.com
Ritual | sub | RITUAL COM, RITUAL VITAMINS, RITUAL | ritual.com | 30-60 | ritual.com
# Dating
Tinder | sub | TINDER | gotinder.com, tinder.com | 8-45 | tinder.com
Bumble | sub | BUMBLE | bumble.com, team.bumble.com | 15-80 | bumble.com
Hinge | sub | HINGE | hinge.co | 15-55 | hinge.co
Match | sub | MATCH COM, MATCH GROUP | match.com | 15-50 | www.match.com
# Learning
Duolingo | sub | DUOLINGO | duolingo.com | 7-30 | www.duolingo.com/settings/subscription
MasterClass | sub | MASTERCLASS | masterclass.com | 10-20 | www.masterclass.com/account
Skillshare | sub | SKILLSHARE | skillshare.com | 8-32 | www.skillshare.com/settings/payments
Coursera | sub | COURSERA | coursera.org | 33-59 | www.coursera.org/my-purchases
Udemy | mixed | UDEMY | udemy.com | 16-35 | www.udemy.com/dashboard/purchase-history
Brilliant | sub | BRILLIANT ORG, BRILLIANT | brilliant.org | 10-28 | brilliant.org/account
Babbel | sub | BABBEL | babbel.com | 7-18 | my.babbel.com
Rosetta Stone | sub | ROSETTA STONE | rosettastone.com | 10-16 | www.rosettastone.com
DataCamp | sub | DATACAMP | datacamp.com | 13-39 | www.datacamp.com/profile/billing
Codecademy | sub | CODECADEMY | codecademy.com | 15-40 | www.codecademy.com/account/billing
Chegg | sub | CHEGG | chegg.com | 10-20 | www.chegg.com/my/subscriptions
Quizlet | sub | QUIZLET | quizlet.com | 3-8 | quizlet.com/settings
Ancestry | sub | ANCESTRY | ancestry.com | 12-60 | www.ancestry.com/account
ABCmouse | sub | ABCMOUSE, AGE OF LEARNING | ageoflearning.com | 5-15 | www.abcmouse.com
# Food & deliveries
HelloFresh | sub | HELLOFRESH, HELLO FRESH | hellofresh.com, hellofresh.ca | 40-500 | www.hellofresh.com/my-account
Factor | sub | FACTOR75, FACTOR 75, FACTOR MEALS | factor75.com | 50-600 | www.factor75.com
Blue Apron | sub | BLUE APRON, BLUEAPRON | blueapron.com | 40-400 | www.blueapron.com/account
Home Chef | sub | HOME CHEF, HOMECHEF | homechef.com | 40-400 | www.homechef.com
ButcherBox | sub | BUTCHERBOX, BUTCHER BOX | butcherbox.com | 140-340 | www.butcherbox.com
Imperfect Foods | sub | IMPERFECT FOODS, MISFITS MARKET | imperfectfoods.com, misfitsmarket.com | 40-300 | www.misfitsmarket.com
Goodfood | sub | GOODFOOD, MAKEGOODFOOD | makegoodfood.ca | 40-400 | www.makegoodfood.ca
Chefs Plate | sub | CHEFS PLATE, CHEFSPLATE | chefsplate.com | 40-300 | www.chefsplate.com
Trade Coffee | sub | TRADE COFFEE, DRINKTRADE | drinktrade.com | 15-50 | www.drinktrade.com
Purity Coffee | sub | PURITY COFFEE | puritycoffee.com | 20-70 | puritycoffee.com
Winc | sub | WINC COM | winc.com | 40-100 | www.winc.com
Firstleaf | sub | FIRSTLEAF | firstleaf.com | 40-100 | www.firstleaf.com
# Shopping
Dollar Shave Club | sub | DOLLAR SHAVE, DOLLARSHAVECLUB | dollarshaveclub.com | 5-30 | www.dollarshaveclub.com
Harry's | sub | HARRYS COM, HARRY S INC | harrys.com | 5-30 | www.harrys.com
FabFitFun | sub | FABFITFUN | fabfitfun.com | 18-25 | fabfitfun.com
Ipsy | sub | IPSY | ipsy.com | 12-65 | www.ipsy.com
Birchbox | sub | BIRCHBOX | birchbox.com | 13-20 | www.birchbox.com
Stitch Fix | mixed | STITCH FIX, STITCHFIX | stitchfix.com | | www.stitchfix.com
BarkBox | sub | BARKBOX, BARK BOX, BARK SUPER CHEWER | barkbox.com, bark.co | 23-50 | www.barkbox.com
The Farmer's Dog | sub | FARMERS DOG, THE FARMERS DOG, FARMER S DOG | thefarmersdog.com | 40-600 | www.thefarmersdog.com
Ollie | sub | MYOLLIE, OLLIE PETS | myollie.com | 40-400 | app.myollie.com
Quip | sub | GETQUIP, QUIP NYC | getquip.com | 3-15 | www.getquip.com
Grove | sub | GROVE COLLABORATIVE | grove.co | 1-4 | www.grove.co
Rent the Runway | sub | RENT THE RUNWAY, RENTTHERUNWAY | renttherunway.com | 90-240 | www.renttherunway.com
# Money
Rocket Money | sub | ROCKET MONEY, TRUEBILL | rocketmoney.com | 5-14 | app.rocketmoney.com
YNAB | sub | YNAB, YOU NEED A BUDGET, YOUNEEDABUDGET | ynab.com | 8-15 | app.ynab.com/settings
Monarch Money | sub | MONARCH MONEY, MONARCHMONEY | monarchmoney.com, monarch.com | 8-15 | app.monarchmoney.com/settings/billing
Copilot Money | sub | COPILOT MONEY | copilot.money | 7-13 | copilot.money
Credit Karma | spend | CREDIT KARMA | creditkarma.com | |
Experian | sub | EXPERIAN | experian.com | 20-35 | usa.experian.com
Robinhood Gold | sub | ROBINHOOD GOLD | | 4-6 | robinhood.com/account
Coinbase One | sub | COINBASE ONE | | 5-30 | www.coinbase.com/one
Wealthsimple | spend | WEALTHSIMPLE | wealthsimple.com | |
SimpleFIN | sub | SIMPLEFIN | simplefin.org | 1-2 | beta-bridge.simplefin.org
TurboTax | spend | TURBOTAX, INTUIT TURBOTAX | turbotax.intuit.com | |
# Work
ZipRecruiter | sub | ZIPRECRUITER | ziprecruiter.com | 16-400 | www.ziprecruiter.com
Regus | sub | REGUS, IWG | regus.com | 29-900 | www.regus.com
WeWork | sub | WEWORK | wework.com | 29-900 | www.wework.com
AAA | sub | AAA MEMBERSHIP, AAA MEMBER, CAA MEMBERSHIP, AAA MWG, AAA NCNU | aaa.com | 4-15 |
# Phone & internet
Quantum Fiber | bill | QUANTUM FIBER, QUANTUMFIBER, CENTURYLINK, LUMEN | quantumfiber.com, centurylink.com | 30-165 | www.quantumfiber.com
Comcast Xfinity | bill | COMCAST, XFINITY | xfinity.com, comcast.net | 30-300 | customer.xfinity.com
Spectrum | bill | SPECTRUM, CHARTER COMM | spectrum.net, charter.com | 30-250 | www.spectrum.net
Cox | bill | COX COMM, COX COMMUNICATIONS | cox.com | 40-250 | www.cox.com
AT&T | bill | AT&T, ATT BILL, ATT PAYMENT, ATT MOB | att.com, att-mail.com | 30-300 | www.att.com
Verizon | bill | VERIZON, VZWRLSS, VZW | verizon.com, vzw.com, verizonwireless.com | 30-300 | www.verizon.com
T-Mobile | bill | T MOBILE, TMOBILE | t-mobile.com | 25-300 | account.t-mobile.com
Mint Mobile | bill | MINT MOBILE, MINTMOBILE | mintmobile.com | 15-45 | my.mintmobile.com
Google Fi | bill | GOOGLE FI, GOOGLE PROJECT FI | | 20-150 | fi.google.com
Visible | bill | VISIBLE SERVICE, VISIBLE COM | visible.com | 20-45 | www.visible.com
US Mobile | bill | US MOBILE, USMOBILE | usmobile.com | 10-50 | www.usmobile.com
Cricket | bill | CRICKET WIRELESS | cricketwireless.com | 25-140 | www.cricketwireless.com
Starlink | bill | STARLINK | starlink.com | 40-250 | www.starlink.com/account
Rogers | bill | ROGERS, ROGERS WIRELESS | rogers.com | 30-300 | www.rogers.com
Bell | bill | BELL CANADA, BELL MOBILITY, BELL CANADA OB | bell.ca | 30-300 | mybell.bell.ca
Telus | bill | TELUS, TELUS MOBILITY, TELUS COMMUNICATIONS | telus.com | 30-300 | www.telus.com
Shaw | bill | SHAW CABLE, SHAW COMM, SHAW CABLESYSTEMS | shaw.ca | 40-200 | my.shaw.ca
Freedom Mobile | bill | FREEDOM MOBILE | freedommobile.ca | 20-100 | myaccount.freedommobile.ca
Fido | bill | FIDO, FIDO MOBILE | fido.ca | 20-120 | www.fido.ca
Koodo | bill | KOODO | koodomobile.com | 20-120 | www.koodomobile.com
Frontier | bill | FRONTIER COMM, FRONTIER COMMUNICATIONS | frontier.com | 30-150 | frontier.com
# Home & utilities
PG&E | bill | PG&E, PGANDE | pge.com | 20-900 | www.pge.com
~Electricity | bill | ELECTRIC, POWER CO, POWER COMPANY; CON ED/CONED/CON EDISON/CONSOLIDATED EDISON, EDISON, DUKE ENERGY/DUKEENERGY, IDAHO POWER, ROCKY MOUNTAIN POWER, XCEL ENERGY, DOMINION ENERGY, FPL, GEORGIA POWER, BC HYDRO, HYDRO ONE, TORONTO HYDRO, HYDRO QUEBEC, ENMAX, EPCOR, PUGET SOUND ENERGY | | |
~Gas utility | bill | NATURAL GAS, GAS COMPANY; INTERMOUNTAIN GAS, SOCALGAS/SO CAL GAS/SOUTHERN CALIFORNIA GAS, ENBRIDGE, FORTISBC, ATCO | | |
~Water & waste | bill | WATER UTILITY, WATER DEPT, CITY OF, SEWER, UTILITIES, UTILITY; WASTE MANAGEMENT/WM COM/=WM, REPUBLIC SERVICES | | |
~Rent & mortgage | bill | RENT, MORTGAGE, APARTMENTS, PROPERTY MGMT, PROPERTY MANAGEMENT, HOA, HOA DUES, STRATA; ROCKET MORTGAGE, BILT/BILT RENT/BPS BILT REWARDS/BILT HOUSING, RENTCAFE, CLICKPAY | | |
~Insurance | bill | INSURANCE, HEALTH PLAN, PET INSURANCE; STATE FARM, GEICO, PROGRESSIVE, ALLSTATE, LIBERTY MUTUAL, USAA P&C, FARMERS INS, LEMONADE/LEMONADE INS, INTACT, AVIVA, MANULIFE, SUN LIFE, BLUE CROSS, NATIONWIDE, ROOT INS, TRUPANION, FETCH PET/FETCH FETCHINC, HEALTHY PAWS, PETS BEST, FIGO, EMBRACE PET, SPOT PET | geico.com, progressive.com, statefarm.com, lemonade.com | |
~Loan payment | bill | LOAN, LOAN PMT, AUTO LOAN, STUDENT LN, STUDENT LOAN; NELNET, NAVIENT, MOHELA, SOFI, TOYOTA FINANCIAL, HONDA FINANCIAL, FORD CREDIT, ALLY AUTO, GM FINANCIAL, TESLA FINANCE | | |
~Childcare | bill | DAYCARE, CHILD CARE, CHILDCARE, PRESCHOOL, MONTESSORI, TUITION; KINDERCARE, BRIGHT HORIZONS | | |
Tesla | mixed | TESLA, TESLA INC, TESLA SUBSCRIPTION | tesla.com | 9-200 | www.tesla.com/teslaaccount
# Everyday spending
Amazon | spend | AMAZON, AMZN, AMZN MKTP, AMAZON MKTPL, AMAZON MKTPLACE, AMAZON COM, WHOLEFDS, WHOLE FOODS, AMAZON FRESH, AMAZON RETA, AMAZON MARK | | |
Pandora Jewelry | spend | PANDORA JEWELRY, PANDORA JEWELLERY, PANDORA JEWEL, PANDORA JEWELERS | pandora.net | |
Crave Cookies | spend | CRAVE COOKIES, CRAVE COOKIE | cravecookies.com | |
~Groceries | spend | COSTCO WHSE, COSTCO, TRADER JOE, TRADER JOES, SAFEWAY, KROGER, ALBERTSONS, PUBLIX, ALDI, WINCO, WINCO FOODS, FRED MEYER, SPROUTS, WEGMANS, H E B, HEB, LOBLAWS, SOBEYS, SAVE ON FOODS, NO FRILLS, METRO, REAL CDN, SUPERSTORE, CO OP, COOP, GROCERY, MARKET, FOODS, SUPERMARKET, FOOD LION, GIANT, MEIJER, STOP & SHOP, FARM BOY, WALMART, WAL MART, WM SUPERCENTER, TARGET, SAMS CLUB, SAMSCLUB, INSTACART, IC INSTACART | | |
~Dining | spend | STARBUCKS, TIM HORTONS, MCDONALD, MCDONALD S, MCDONALDS, CHIPOTLE, DUNKIN, SUBWAY, CHICK FIL A, WENDYS, TACO BELL, PANERA, SWEETGREEN, DOMINO S, DOMINOS, PIZZA, COFFEE, CAFE, RESTAURANT, GRILL, BAKERY, BREWING, BREWERY, BAR, SUSHI, TACOS, TAQUERIA, BURGER, KITCHEN, DELI, BISTRO, PUB, DUTCH BROS, IN N OUT, FIVE GUYS, SHAKE SHACK, DOORDASH, DD DOORDASH, UBER EATS, UBEREATS, GRUBHUB, SKIPTHEDISHES, SKIP THE DISHES, POSTMATES, SEAMLESS, ESPRESSO, ROASTERS, ICE CREAM, DONUTS, THAI, RAMEN, EATERY | | |
~Transport | spend | UBER, UBER TRIP, LYFT, LYFT RIDE, SHELL, CHEVRON, EXXON, EXXONMOBIL, BP, ARCO, MOBIL, PETRO CANADA, PETRO CAN, ESSO, CIRCLE K, 7 ELEVEN, MAVERIK, SINCLAIR, CONOCO, TEXACO, SUNOCO, WAWA, SHEETZ, FUEL, GAS BAR, GAS STATION, PARKING, PARKMOBILE, PAYBYPHONE, SPOTHERO, IMPARK, MTA, CLIPPER, PRESTO, TRANSIT, TOLL, FASTRAK, E ZPASS, EZPASS, BIRD, LIME, AMTRAK, VIA RAIL, CAR WASH, SUPERCHARGER | | |
~Travel | spend | AIRLINES, AIRLINE, DELTA AIR, UNITED, ALASKA AIR, SOUTHWES, AIR CANADA, WESTJET, AIRBNB, HOTEL, MARRIOTT, HILTON, HYATT, BOOKING COM, EXPEDIA, HERTZ, AVIS, ENTERPRISE RENT, TURO, VRBO, WIFIONBOARD | | |
~Shops | spend | HOME DEPOT, LOWES, IKEA, BEST BUY, APPLE STORE, NIKE, REI, SEPHORA, ULTA, TJ MAXX, MARSHALLS, NORDSTROM, MACYS, ETSY, EBAY, CVS, CVS PHARMACY, WALGREENS, RITE AID, PHARMACY, SHOPPERS DRUG, LONDON DRUGS, CANADIAN TIRE, WINNERS, DOLLARAMA, DOLLAR TREE, DOLLAR GENERAL, LULULEMON, ACE HARDWARE, PETSMART, PETCO, CHEWY, STAPLES, LIQUOR, WINE, DISPENSARY, SALON, BARBER, BARBERSHOP, SPA, NAILS, FLORIST, THRIFT, GOODWILL, USPS, UPS STORE, FEDEX, TICKETMASTER, FANDANGO, AMC THEATRES, CINEPLEX, STUBHUB, EVENTBRITE, VET, VETERINARY, ANIMAL HOSPITAL | | |
~Healthcare | spend | DENTAL, DENTIST, MEDICAL, CLINIC, HOSPITAL, PHYSIO, CHIROPRACTIC, OPTOMETRY, DERMATOLOGY, LABCORP, QUEST DIAGNOSTICS, ORTHODONTICS, COUNSELING, COUNSELLING, COUNSEL, THERAPY, THERAPIST, THERAPISTS, PSYCHOLOGY, SPINAL CARE, SPINE, MASSAGE, ACUPUNCTURE, WELLNESS, PSYCHIATRY, PEDIATRICS, VISION, EYE CARE | | |
~Transfers | spend | TRANSFER, E TRANSFER, ETRANSFER, E TFR, ETFR, INTERAC E TRANSFER, ZELLE, VENMO, CASH APP, CASHAPP, SQC CASH APP, ATM, WITHDRAWAL, DEPOSIT, PAYROLL, DIRECT DEP, CREDIT CARD PAYMENT, CARD PAYMENT, CREDIT CRD AUTOPAY, CREDIT CRD, CARDMEMBER SERV, AUTOPAY PYMT, EPAY, AMEX EPAYMENT, ONLINE PAYMENT, PAYMENT THANK YOU, THANK YOU, INTEREST, INTEREST CHARGE, OVERDRAFT, SERVICE CHARGE, WIRE, CHECK, CHEQUE, FEE, FEES, FOREIGN TRANSACTION, FINANCE CHARGE, WEALTHFRONT, FIDELITY, VANGUARD, SCHWAB, ROBINHOOD, MARCUS, COINBASE, ACORNS, BETTERMENT, SAVINGS, IRS, CRA, TAX, DONATION | | |
"""
