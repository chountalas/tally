/// Logo and brand colour for each service in the catalog: name | colour | logo.
/// Services without a logo get their first letter in the brand colour instead.
/// Logos and most colours come from Simple Icons (CC0-1.0).
let brandTable = """
Netflix | E50914 | netflix
Disney+ | 113CCF
Hulu | 1CE783
HBO Max | 000000 | hbomax
Paramount+ | 0064FF | paramountplus
Peacock | FFB800
Apple TV+ | 000000 | appletv
Prime Video | 00A8E1
YouTube Premium | FF0000 | youtube
YouTube TV | FF0000 | youtubetv
Crave | 0099FF
Crunchyroll | FF5E00 | crunchyroll
ESPN+ | E4002B
DAZN | F8F8F5 | dazn
fuboTV | FA4616
Sling TV | 0067F5
Philo | 8A3FFC
Starz | 082125 | starz
AMC+ | 1F6FEB
Shudder | E50914
MUBI | 000000 | mubi
Criterion Channel | 111111
BritBox | 0F1E5A
Curiosity Stream | F5A623
Nebula | 2CADFE | nebula
Twitch | 9146FF | twitch
Plex | EBAF00 | plex
F1 TV | E10600 | f1
NBA League Pass | 253B73 | nba
MLB.TV | 041E42 | mlb
Sportsnet+ | 003DA5
Dropout | FFD400
Vimeo | 1AB7EA | vimeo
Regal Unlimited | F26522
AMC Stubs A-List | E21A23
Spotify | 1ED760 | spotify
Apple Music | FA243C | applemusic
TIDAL | 000000 | tidal
Audible | F8991C | audible
Pandora | 224099 | pandora
SiriusXM | 0000EB
SoundCloud | FF5500 | soundcloud
Qobuz | 0070EF
Deezer | A238FF | deezer
YouTube Music | FF0000 | youtubemusic
Amazon Music | 25D1DA
Splice | 0091FF
DistroKid | 231F20 | distrokid
Pocket Casts | F43E37 | pocketcasts
Overcast | FC7E0F | overcast
ChatGPT | 0D0D0D | openai
OpenAI API | 0D0D0D | openai
Claude | D97757 | claude
Anthropic API | D97757 | anthropic
Gemini | 8E75B2 | googlegemini
Perplexity | 1FB8CD | perplexity
Midjourney | 2B4C7E
Cursor | 000000 | cursor
GitHub Copilot | 000000 | githubcopilot
Grok | 111111
ElevenLabs | 000000 | elevenlabs
Runway | 111111
Suno | 000000 | suno
Replit | F26207 | replit
Lovable | FF5C5C
Bolt | 111111
Windsurf | 0B100F | windsurf
Poe | 5D5CDE | poe
Jasper | FA4F64
Otter | 1F6BFF
Wispr Flow | 7C5CFF
Granola | 7BA05B
Raycast | FF6363 | raycast
Kagi | FFB319 | kagi
CodeRabbit | FF570A | coderabbit
Warp | 01A4FF | warp
OpenRouter | 94A3B8 | openrouter
Replicate | 000000 | replicate
Adobe | FF0000
Microsoft 365 | D83B01
Microsoft | 00A4EF
Notion | 000000 | notion
Figma | F24E1E | figma
Canva | 00C4CC
Superhuman | 6B4EFF
Slack | 4A154B
Zoom | 0B5CFF | zoom
GitHub | 181717 | github
GitLab | FC6D26 | gitlab
Linear | 5E6AD2 | linear
Asana | F06A6A | asana
Trello | 0052CC | trello
Todoist | E44332 | todoist
TickTick | 4772FA | ticktick
Things | 2473E7 | things
Evernote | 00A82D | evernote
Obsidian | 7C3AED | obsidian
Airtable | 18BFFF | airtable
Setapp | E6C3A5 | setapp
CleanMyMac | E34BA9
Grammarly | 027E6F | grammarly
Zapier | FF4F00 | zapier
Make | 6D00CC | make
n8n | EA4B71 | n8n
Calendly | 006BFF | calendly
Loom | 625DF5 | loom
Miro | 050038 | miro
Webflow | 146EF5 | webflow
Framer | 0055FF | framer
Squarespace | 000000 | squarespace
Wix | 0C6EFC | wix
WordPress.com | 21759B | wordpress
Shopify | 7AB55C | shopify
Mailchimp | FFE01B | mailchimp
Klaviyo | 232426
Kit | 000000 | kit
beehiiv | FF5E8A
Buffer | 231F20 | buffer
Hootsuite | FF4C46 | hootsuite
Intuit QuickBooks | 2CA01C | quickbooks
FreshBooks | 0075DD
Xero | 13B5EA | xero
JetBrains | 000000 | jetbrains
Sketch | F7B500 | sketch
Fantastical | E8453C
Carrot Weather | 2E9BE6
Flighty | 1C6EF2
Descript | 0062FF
CapCut | 111111
Readwise | 2F6FED
Typeform | 262627 | typeform
DocuSign | 4C00FF
Dropbox Sign | 0061FF | dropbox
Parallels | D9222A
CleanShot | 2C7BE5
Ahrefs | FF8800
Semrush | FF642D | semrush
Convex | EE342F | convex
Twilio | F22F46
Resend | 000000 | resend
PlanetScale | 000000 | planetscale
iCloud+ | 3693F3 | icloud
Google One | 4285F4 | google
Google Workspace | 4285F4 | google
Google Cloud | 4285F4 | googlecloud
Dropbox | 0061FF | dropbox
Box | 0061D5 | box
Backblaze | E21E29 | backblaze
AWS | FF9900
Vercel | 000000 | vercel
Netlify | 00C7B7 | netlify
Cloudflare | F38020 | cloudflare
DigitalOcean | 0080FF | digitalocean
Heroku | 430098
Render | 000000 | render
Railway | 0B0D0E | railway
Fly.io | 24175B | flydotio
Supabase | 3FCF8E | supabase
Hetzner | D50C2D | hetzner
Hostinger | 673DE6 | hostinger
Bluehost | 3575D3
SiteGround | 7B2CBF
GoDaddy | 1BDBDB | godaddy
Namecheap | DE3723 | namecheap
Porkbun | EF7878 | porkbun
Sentry | 362D59 | sentry
RevenueCat | F2545B | revenuecat
Expo | 1C2024 | expo
Apple Developer Program | 000000 | apple
1Password | 3B66BC | 1password
Bitwarden | 175DDC | bitwarden
LastPass | D32D27 | lastpass
Dashlane | 0E353D | dashlane
NordVPN | 4687FF | nordvpn
ExpressVPN | DA3940 | expressvpn
Surfshark | 1EBFBF | surfshark
Mullvad | 294D73 | mullvad
Proton | 6D4AFF | proton
Fastmail | 0067B9
HEY | 5522FA | hey
DeleteMe | 2E6BE6
Aura | 5A31F4
LifeLock | D7182A
McAfee | C01818 | mcafee
Malwarebytes | 0D3ECC | malwarebytes
SimpliSafe | 006AFF
Ring | 1C9AD6 | ring
ADT | 0061AA
Tailscale | 242424 | tailscale
New York Times | 000000 | newyorktimes
The Athletic | 111111
Wall Street Journal | 111111
Washington Post | 231F20 | thewashingtonpost
The Economist | E3120B
Financial Times | C77B57
The Atlantic | E7131A
The New Yorker | 111111
Bloomberg | 2800D7
The Globe and Mail | DA161F
The Guardian | 052962 | theguardian
Los Angeles Times | 111111
Medium | 000000 | medium
Substack | FF6719 | substack
Apple News+ | FD415E | applenews
Kindle Unlimited | FF9900
Scribd | 1E7B85
Blinkist | 2CE080
Consumer Reports | 00AE4D
Patreon | 000000 | patreon
OnlyFans | 00AFF0 | onlyfans
Discord Nitro | 5865F2 | discord
X Premium | 000000 | x
Reddit Premium | FF4500 | reddit
Snapchat+ | FFFC00 | snapchat
Meta Verified | 0467DF | meta
LinkedIn Premium | 0A66C2
Skool | F2C14E
Ko-fi | FF6433 | kofi
Buy Me a Coffee | FFDD00 | buymeacoffee
Xbox Game Pass | 107C10
PlayStation Plus | 0070D1 | playstation
PlayStation | 0070D1 | playstation
Nintendo Switch Online | E60012
Nintendo | E60012
Steam | 000000 | steam
Epic Games | 313131 | epicgames
EA Play | 000000 | ea
Ubisoft+ | 000000 | ubisoft
Roblox | 000000 | roblox
GeForce NOW | 76B900 | nvidia
Blizzard | 4381C3 | battledotnet
Chess.com | 81B64C | chessdotcom
Apple Arcade | 000000 | applearcade
Amazon Prime | 00A8E1
Apple One | 000000 | apple
Walmart+ | 0071DC
Costco membership | E31837
Sam's Club membership | 0067A0
Uber One | 000000 | uber
DashPass | FF3008 | doordash
Instacart+ | 43B02A | instacart
Grubhub+ | F63440
Lyft Pink | FF00BF | lyft
Thrive Market | 3E7C4F
Peloton | 181A1D | peloton
Strava | FC4C02 | strava
WHOOP | 111111
Oura | 2F4A52
Apple Fitness+ | 000000 | apple
Fitbit Premium | 00B0B9 | fitbit
Planet Fitness | 7A2A90
LA Fitness | F26522
Equinox | 111111
24 Hour Fitness | D31145
Gold's Gym | E0A800
Anytime Fitness | 6E3FA3
GoodLife Fitness | D7182A
Orangetheory | F58220
Crunch Fitness | F36F21
YMCA | 0089D0
ClassPass | 0055FF
Life Time | 111111
AllTrails | 142800 | alltrails
MyFitnessPal | 0066EE
Zwift | FC6719
Headspace | F47D31 | headspace
Calm | 2F80ED
BetterHelp | 325343
Hims | 8C6A4F
Hers | B77A8D
Noom | FB513B
WeightWatchers | 0222D0
Function Health | B5532D
One Medical | 005450
AG1 | 1F4D3A
Ritual | F5C400
Tinder | FF6B6B | tinder
Bumble | FFC629
Hinge | 111111
Match | 3B5EDF
Duolingo | 58CC02 | duolingo
MasterClass | E32652
Skillshare | 00FF84 | skillshare
Coursera | 0056D2 | coursera
Udemy | A435F0 | udemy
Brilliant | 111111
Babbel | FF7D00
Rosetta Stone | 0098DB
DataCamp | 03EF62 | datacamp
Codecademy | 1F4056 | codecademy
Chegg | EB7100
Quizlet | 4255FF | quizlet
Ancestry | 6C9A2D
ABCmouse | F7B500
HelloFresh | 99CC33 | hellofresh
Factor | 111111
Blue Apron | 0F346C
Home Chef | 0B7A4B
ButcherBox | B5121B
Goodfood | 7AB800
Trade Coffee | E4572E
Winc | 7B1E3A
Dollar Shave Club | F26A21
Harry's | 14284B
FabFitFun | F2668B
Ipsy | FF3E9B
Birchbox | E9467C
Stitch Fix | 3AA6A0
BarkBox | 0072CE
The Farmer's Dog | 36563C
Ollie | 2F5D50
Rent the Runway | 111111
Rocket Money | E5383B
YNAB | 3B5EDA
Monarch Money | FF692D
Copilot Money | 2563EB
Credit Karma | 008600
Experian | AF1685
Robinhood Gold | 00C805
Coinbase One | 0052FF
Wealthsimple | 32302F
SimpleFIN | 2E7D32
TurboTax | 236CFF | intuit
ZipRecruiter | 1C8A44
AAA | 003DA5
Comcast Xfinity | 6138F5
Spectrum | 7B16FF | spectrum
Cox | 00AAF4
AT&T | 009FDB | atandt
Verizon | CD040B | verizon
T-Mobile | E20074 | deutschetelekom
Mint Mobile | 5AA66E
Google Fi | 4285F4 | google
Visible | 2747FF
US Mobile | 2D6CDF
Cricket | 60A630
Starlink | 111111
Rogers | DA291C
Bell | 00549A
Telus | 4B286D
Shaw | 0093D0
Freedom Mobile | F58220
Fido | E6B400
Koodo | E31C79
Frontier | E11D2E
Tesla | CC0000 | tesla
Amazon | FF9900
"""
