import Foundation
import Observation
import TallyCore
import TallyLibrary
import TallySources

/// The library on screen. Every change goes through here and is saved in
/// order. Finding subscriptions happens in the background, so the app never
/// waits for it.
@MainActor
@Observable
final class LibraryStore {
    static let shared = LibraryStore()

    enum Phase: Equatable {
        case opening, ready
        case failed(String)
    }

    struct Activity: Equatable {
        var text = "Connecting…"
        var fraction: Double?
    }

    private(set) var phase = Phase.opening
    private(set) var library = Library() { didSet { overview = Overview(library, on: today) } }
    private(set) var overview = Overview(Library(), on: .today())
    private(set) var today = Day.today() { didSet { overview = Overview(library, on: today) } }
    /// Showing invented data. Nothing is saved.
    private(set) var isSample = false
    /// Sources being checked right now.
    private(set) var activity: [UUID: Activity] = [:]
    /// Screenshots being read right now.
    private(set) var pictureReadings: [Task<(found: SeenPicture, problems: [String]), Never>] = []
    private(set) var isLookingUpNames = false
    private(set) var lookupProblem: String?
    /// Something the person should know, shown once.
    var message: String?
    static let nothingNew = "Everything in that picture is on your list already."
    /// What was taken off the list last, while it can still be put back.
    private(set) var removed: Plan?

    /// The main window's, so a removal made in a sheet can be undone after it closes.
    @ObservationIgnored weak var undo: UndoManager?

    @ObservationIgnored private var file: LibraryFile?
    /// The person's own list, set aside while the sample is showing.
    @ObservationIgnored private var own = Library()
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private let secrets = SecretStore(service: Bundle.main.bundleIdentifier ?? "Tally")
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var needsSave = false
    @ObservationIgnored private var finding: Task<Void, Never>?
    @ObservationIgnored private var needsFinding = false
    /// When a check last failed. Asking a server again on every visit could
    /// lock the account or use up the day's requests.
    @ObservationIgnored private var failures: [UUID: Date] = [:]
    /// Checks the person is waiting for, the ones already running when they asked included.
    @ObservationIgnored private var asked: Set<UUID> = []
    /// Goes up when the whole library is swapped or erased, so work that began
    /// before can't bring the old one back.
    @ObservationIgnored private var era = 0
    @ObservationIgnored private var signingOut: Task<Void, Never>?

    var isUpdating: Bool { activity.isEmpty == false }
    /// The person's own list, also while the sample is showing.
    var ownLibrary: Library { isSample ? own : library }

    // MARK: Opening

    /// The window and a shortcut can both ask for this. It happens once.
    func open() async {
        if opening == nil, phase == .opening { opening = Task { await load() } }
        await opening?.value
    }

    private func load() async {
        do {
            let file = try LibraryFile.standard()
            self.file = file
            let saved = try await Self.load(file)
            if let saved {
                library = saved.library
                if saved.isFromBackup {
                    message = "Your list was damaged, so Tally went back to the version saved just before. Check that your last change is still there."
                }
            }
            // Ready first: until then nothing may change the list or save it.
            phase = .ready
            if saved != nil { await find() } else { await OldVersion.retire() }
            updateIfStale()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    @concurrent
    private static func load(_ file: LibraryFile) async throws -> (library: Library, isFromBackup: Bool)? {
        try file.load()
    }

    func showSample() {
        guard phase == .ready, isSample == false else { return }
        own = library
        isSample = true
        replace(with: .sample(today: today))
    }

    func leaveSample() {
        guard isSample else { return }
        isSample = false
        replace(with: own)
        own = Library()
    }

    private func replace(with new: Library) {
        era += 1
        removed = nil
        library = new
    }

    /// Call when the app comes to the front, since days pass while it is open.
    func refreshDay() {
        let day = Day.today()
        if day != today {
            today = day
            Task { await find() }
        }
        updateIfStale()
        // Turning notifications back on in the system's settings sets nothing by itself.
        Task { if isSample == false, await Reminders.areMissing(for: library, today: today) { await refreshReminders() } }
    }

    // MARK: Changing and saving

    /// Call after the person allows notifications, which nothing else notices.
    /// Goes through `save`, so two refreshes never replace each other's reminders.
    func refreshReminders() async {
        save()
        await finishSaving()
    }

    /// Does nothing until the saved list is open. Saving an empty one over a
    /// list that couldn't be read would lose it.
    func change(_ body: (inout Library) -> Void) {
        guard phase == .ready else { return }
        body(&library)
        save()
    }

    /// For changes that can alter what counts as a subscription.
    func changeAndFind(_ body: (inout Library) -> Void) {
        change(body)
        Task { await find() }
    }

    /// "It’s a subscription" for something Tally had left out. Returns the plan it became.
    func keep(_ item: Skipped) async -> UUID? {
        let era = era
        change { $0.answer(item) }
        await find()
        guard era == self.era else { return nil }
        var id: UUID?
        change { id = $0.keep(item, today: today) }
        return id
    }

    /// "No", "Not a subscription" and "Delete". All three can be taken back.
    func remove(_ id: UUID) {
        guard let plan = library.plans.first(where: { $0.id == id }) else { return }
        removed = plan
        change { $0.remove(id) }
        // Not into another list: this one may have been erased since.
        undo?.registerUndo(withTarget: self) { [era] store in MainActor.assumeIsolated { if store.era == era { store.putBack(plan) } } }
        undo?.setActionName("Remove \(plan.name)")
    }

    func undoRemoval() {
        guard let plan = removed else { return }
        // Through the Edit menu's own undo when it's next there, so it isn't offered again.
        if undo?.undoActionName == "Remove \(plan.name)" { undo?.undo() }
        putBack(plan)
    }

    private func putBack(_ plan: Plan) {
        if removed?.id == plan.id { removed = nil }
        change { [today] in $0.restore(plan, today: today) }
    }

    func forgetRemoved() {
        removed = nil
    }

    private func save() {
        guard let file, isSample == false, phase == .ready else { return }
        needsSave = true
        guard saving == nil else { return }
        saving = Task {
            while needsSave {
                needsSave = false
                // The sample can open while this waits its turn.
                let list = ownLibrary
                do {
                    try await Self.write(list, to: file)
                } catch {
                    message = "Tally couldn’t save your list. \(error.localizedDescription)"
                }
                await Reminders.refresh(for: list, today: today)
            }
            saving = nil
        }
    }

    @concurrent
    private static func write(_ library: Library, to file: LibraryFile) async throws {
        try file.save(library)
    }

    func finishSaving() async {
        await saving?.value
    }

    private func find() async {
        needsFinding = true
        if finding == nil {
            finding = Task {
                while needsFinding {
                    needsFinding = false
                    let era = era
                    let result = await Self.findings(in: library, today: today)
                    // If something changed meanwhile, look again with the new facts.
                    if needsFinding == false, era == self.era { change { $0.apply(result, today: today) } }
                }
                finding = nil
            }
        }
        await finding?.value
    }

    @concurrent
    private static func findings(in library: Library, today: Day) async -> DetectionResult {
        library.findings(today: today)
    }

    // MARK: Connecting

    /// Signs in first, so a wrong password is caught before anything is saved.
    func connectMail(_ provider: MailProvider, address: String, password: String) async throws {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let era = era
        try await MailScanner(provider: provider, address: address, password: password).checkSignIn()
        try Task.checkCancellation()
        guard era == self.era, phase == .ready else { throw Interrupted() }
        leaveSample()
        let kind = Source.Kind.mail(host: provider.host, address: address)
        let source = library.sources.first { $0.kind == kind } ?? Source(kind: kind, name: address, added: today)
        try secrets.save(password, for: source.secretName)
        addIfNew(source)
    }

    /// Names the app to Google. Not a secret. A build without one leaves the button out.
    static let googleClientID = (Bundle.main.object(forInfoDictionaryKey: "TallyGoogleClientID") as? String).flatMap { $0.isEmpty ? nil : $0 }

    /// The person said yes on Google's page, which handed back `callback`.
    func connectGoogle(_ signIn: GoogleSignIn, callback: URL) async throws {
        let era = era
        let grant = try await signIn.finish(callback)
        var known: String?
        do {
            let address = try await grant.address()
            known = address
            try Task.checkCancellation()
            guard era == self.era, phase == .ready else { throw Interrupted() }
            leaveSample()
            let kind = Source.Kind.google(address: address)
            let source = library.sources.first { $0.kind == kind } ?? Source(kind: kind, name: address, added: today)
            try secrets.save(grant.key, for: source.secretName)
            addIfNew(source)
        } catch {
            if ownLibrary.mayCancelGoogleKey(for: known) { signOut([grant.key]) }
            throw error
        }
    }

    #if os(macOS)
    /// Reads the emails Apple Mail keeps on this Mac, from the folder the person picked.
    func connectAppleMail(_ folder: URL) async {
        let era = era
        do {
            let bookmark = try AppleMailFolder.bookmark(for: folder)
            try AppleMail(folder: folder).check()
            guard era == self.era, phase == .ready else { return }
            leaveSample()
            let source = library.sources.first { $0.kind == .appleMail } ?? Source(kind: .appleMail, name: "Apple Mail", added: today)
            try secrets.save(bookmark, for: source.secretName)
            addIfNew(source)
        } catch {
            message = error.localizedDescription
        }
    }
    #endif

    /// A setup token works once and is swapped for a lasting read-only link.
    func connectBank(setupToken: String) async throws {
        let era = era
        let access = try await SimpleFINClient.claim(setupToken: setupToken)
        try Task.checkCancellation()
        guard era == self.era, phase == .ready else { throw Interrupted() }
        leaveSample()
        let source = library.sources.first { $0.kind == .bank } ?? Source(kind: .bank, name: "Bank feed", added: today)
        try secrets.save(access.absoluteString, for: source.secretName)
        addIfNew(source)
    }

    /// Everything was erased while a server was answering. Adding the account
    /// now would bring back what the person just deleted.
    private struct Interrupted: LocalizedError {
        var errorDescription: String? { "Your list changed while Tally was connecting. Try again." }
    }

    private func addIfNew(_ source: Source) {
        change { library in
            if library.sources.contains(where: { $0.id == source.id }) == false { library.add(source) }
            library.updateSource(source.id) { ($0.problem, $0.trouble) = (nil, nil) }
        }
        update([source.id])
    }

    func openStatements(_ urls: [URL]) async {
        // A file can be what launched the app. Adding it before the saved list
        // is read would replace that list.
        await open()
        guard phase == .ready else { return }
        // Bank files first. A picture can take a while, or be cancelled.
        let pictures = urls.filter(StatementFile.isPicture)
        if pictures.count < urls.count { await openFiles(urls.filter { StatementFile.isPicture($0) == false }) }
        await openPictures(pictures.map { url in { try await StatementFile.readPicture(url) } })
    }

    private func openFiles(_ urls: [URL]) async {
        var notes: [String] = []
        for url in urls {
            do {
                let era = era
                let statement = try await StatementFile.read(url)
                guard era == self.era else { return }
                leaveSample()
                let source = Source(kind: .file, name: url.lastPathComponent, added: today)
                change { library in
                    library.add(source)
                    library.file(charges: statement.charges, from: source.id)
                    library.updateSource(source.id) { $0.lastChecked = .now }
                }
                if statement.unreadable > 0 {
                    notes.append("\(url.lastPathComponent): Tally couldn’t read \(statement.unreadable == 1 ? "one row" : "\(statement.unreadable) rows"), so a charge may be missing.")
                }
            } catch {
                notes.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if notes.isEmpty == false { tell(notes.joined(separator: "\n\n")) }
        await find()
        Task { await lookUpNames() }
    }

    /// Shows what screenshots have in them, to look over before any of it counts.
    func openPictures(_ readers: [@Sendable () async throws -> SeenPicture]) async {
        guard readers.isEmpty == false else { return }
        let task = Task { [earlier = pictureReadings.last] in
            _ = await earlier?.value
            return await Self.read(readers)
        }
        pictureReadings.append(task)
        let (found, problems) = await task.value
        guard task.isCancelled == false else { return }
        pictureReadings.removeAll { $0 == task }
        // What was open before it can have added some of them.
        Navigator.shared.showWhenFree { [self] in
            let new = found.filter { isSample || isNew($0) } leavingOut: { isSample || library.current(named: $0, on: today) == nil }
            if new.subscriptions.isEmpty == false { return .seen(new, unread: problems.count) }
            tell(problems.first ?? new.leftOutNote ?? Self.nothingNew)
            return nil
        }
    }

    private func isNew(_ seen: SeenSubscription) -> Bool {
        guard let plan = library.current(named: seen.name, on: today) else { return true }
        // What is still missing is worth having.
        return plan.amount == nil && seen.amount != nil
    }

    /// Without losing what the person hasn't seen yet.
    private func tell(_ text: String) {
        message = [message, text].compactMap(\.self).joined(separator: "\n\n")
    }

    /// The first time, a device can take a while to get ready for it.
    func stopReadingPictures() {
        pictureReadings.forEach { $0.cancel() }
        pictureReadings = []
    }

    private static func read(_ pictures: [@Sendable () async throws -> SeenPicture]) async -> (found: SeenPicture, problems: [String]) {
        var found: [SeenPicture] = [], problems: [String] = []
        for read in pictures where Task.isCancelled == false {
            do {
                found.append(try await read())
            } catch {
                problems.append(error.localizedDescription)
            }
        }
        return (SeenPicture.joined(found), problems)
    }

    func removeSource(_ id: UUID) {
        guard let source = library.sources.first(where: { $0.id == id }) else { return }
        let keys = googleKeys(among: [source.secretName])
        try? secrets.remove(source.secretName)
        changeAndFind { $0.removeSource(id) }
        signOut(keys)
    }

    private func googleKeys(among names: [String]) -> [String] {
        names.filter { $0.hasPrefix(Source.googlePrefix) }.compactMap { try? secrets.secret(for: $0) }
    }

    /// Has Google forget them too. Only a new sign-in waits for it: here they are gone already.
    private func signOut(_ googleKeys: [String]) {
        guard googleKeys.isEmpty == false else { return }
        signingOut = Task { [signingOut] in
            await signingOut?.value
            for key in googleKeys { await GoogleSignIn.signOut(key: key) }
        }
    }

    /// Google cancels every key an account gave Tally, so one that comes too early would be lost.
    func finishSigningOut() async {
        await signingOut?.value
    }

    /// Forgets everything, passwords and keys included.
    func eraseEverything() async {
        while saving != nil { await finishSaving() }
        // Not only for the sources listed: a list that can't be read lists none.
        let keys = googleKeys(among: (try? secrets.names()) ?? [])
        do {
            try secrets.removeAll()
            signOut(keys)
            try file?.erase()
            isSample = false
            own = Library()
            stopReadingPictures()
            Navigator.shared.showNothingElse()
            replace(with: Library())
            phase = .ready
            // An offer turned down for the old list.
            UserDefaults.standard.removeObject(forKey: "hidesSourceOffer")
            await Reminders.clear()
            await OldVersion.retire()
            try OldVersion.eraseList()
        } catch {
            message = "Tally couldn’t erase everything. \(error.localizedDescription)"
        }
    }

    // MARK: Updating

    private func updateIfStale() {
        let limit = Date.now.addingTimeInterval(-12 * 3600)
        let recently = Date.now.addingTimeInterval(-3600)
        // Back from opening Mail, which has new emails by now.
        let isBehind = library.sources.filter { $0.kind == .appleMail && $0.trouble == .notice && ($0.lastChecked ?? .distantPast) < .now.addingTimeInterval(-60) }
        update(library.sources.filter { ($0.lastChecked ?? .distantPast) < limit && (failures[$0.id] ?? .distantPast) < recently }.map(\.id) + isBehind.map(\.id), isAsked: false)
    }

    /// The task is for a pull to refresh, which spins until the check is done.
    @discardableResult
    func update(_ ids: [UUID]? = nil, isAsked: Bool = true) -> Task<Void, Never>? {
        guard isSample == false else { return nil }
        let wanted = library.sources.filter { $0.kind != .file && (ids?.contains($0.id) ?? true) }.map(\.id)
        if isAsked { asked.formUnion(wanted) }
        let targets = wanted.filter { activity[$0] == nil }
        guard targets.isEmpty == false else { return nil }
        for id in targets { activity[id] = Activity() }
        return Task {
            await withTaskGroup(of: Void.self) { group in
                for id in targets { group.addTask { await self.check(id) } }
            }
            await lookUpNames()
        }
    }

    /// A few days are read twice, since an email can arrive late.
    private func mailStart(of source: Source) -> Day {
        source.lastChecked.map { Day($0).adding(days: -3) } ?? today.adding(days: -400)
    }

    private func checkMailbox(_ source: Source, host: String, address: String, password: String) async throws {
        let provider = MailProvider.all.first { $0.host == host } ?? .other(host: host)
        // All of it once more for a mailbox added when Tally believed more senders.
        let isDue = source.completeThrough == nil
        let start = isDue ? today.adding(days: -400) : mailStart(of: source)
        let result = try await MailScanner(provider: provider, address: address, password: password).scan(since: start) { progress in
            Task { @MainActor in self.report(progress, for: source.id) }
        }
        change { library in
            library.file(mail: result.events, from: source.id, isWhole: isDue)
            if isDue { library.updateSource(source.id) { $0.completeThrough = today } }
        }
    }

    private func checkGmail(_ source: Source, key: String) async throws {
        guard let clientID = Self.googleClientID else { throw GoogleSignIn.Failure.signedOut }
        activity[source.id]?.text = "Looking through Gmail…"
        try await GmailScanner(clientID: clientID, key: key).scan(since: mailStart(of: source), skipping: source.readSoFar ?? []) { progress in
            Task { @MainActor in self.report(progress, for: source.id, perMinute: GmailScanner.perMinute) }
        } found: { batch in
            try await self.file(batch, from: source.id)
        }
    }

    /// Right away, so the first subscriptions show while the rest is still being read.
    private func file(_ batch: GmailScanner.Batch, from id: UUID) throws {
        // Removed meanwhile, so there is no point in reading on.
        guard library.sources.contains(where: { $0.id == id }) else { throw CancellationError() }
        change { library in
            library.file(mail: batch.events, from: id)
            library.updateSource(id) { $0.readSoFar = ($0.readSoFar ?? []).union(batch.ids) }
        }
        if batch.events.isEmpty == false { Task { await find() } }
    }

    private func checkBank(_ source: Source, access: URL) async throws {
        activity[source.id]?.text = "Reading transactions…"
        // Banks add late charges to days already read, and a day that
        // was left out has to be asked for again.
        let oldest = today.adding(days: -400)
        let start = max(source.completeThrough?.adding(days: -10) ?? oldest, oldest)
        let end = today
        let client = SimpleFINClient(accessURL: access)
        var snapshot = try await client.snapshot(from: start, through: end.adding(days: 1))
        let accounts = Set(snapshot.accounts.map(\.id))
        if start > oldest, accounts.isSubset(of: source.readAccounts) == false {
            activity[source.id]?.text = "Reading a new account…"
            snapshot = try await client.snapshot(from: oldest, through: end.adding(days: 1))
        }
        change { [snapshot] library in
            library.file(charges: snapshot.charges, from: source.id)
            library.updateSource(source.id) { source in
                let banks = Set(snapshot.accounts.map(\.bank)).filter { $0.isEmpty == false }.sorted()
                if banks.isEmpty == false { source.name = banks.formatted(.list(type: .and)) }
                source.accounts = snapshot.accounts.map(\.name)
                if snapshot.isComplete {
                    source.completeThrough = end
                    source.readAccounts.formUnion(accounts)
                }
            }
        }
        if let notice = snapshot.notices.first { throw SourceNotice(errorDescription: notice) }
    }

    private func check(_ id: UUID) async {
        guard let source = library.sources.first(where: { $0.id == id }) else { return }
        let started = Date.now
        var used: String?
        do {
            guard let secret = try secrets.secret(for: source.secretName) else { throw source.kind == .appleMail ? AppleMail.Failure.noAccess : MissingSecret() }
            used = secret
            switch source.kind {
            case let .mail(host, address): try await checkMailbox(source, host: host, address: address, password: secret)
            case .google: try await checkGmail(source, key: secret)
            case .appleMail:
                #if os(macOS)
                activity[id]?.text = "Looking through Apple Mail…"
                let folder = try AppleMailFolder(bookmark: secret)
                defer { folder.close() }
                // Once a week all of it, for an email an earlier check missed or got wrong.
                let isDue = source.completeThrough.map { $0.adding(days: 7) <= today } ?? true
                // Otherwise what is new, and what was being saved during the last check.
                let saved = isDue ? .distantPast : source.lastChecked?.addingTimeInterval(-24 * 3600) ?? .distantPast
                let result = try await AppleMail(folder: folder.url).scan(since: today.adding(days: -400), savedAfter: saved) { progress in
                    Task { @MainActor in self.report(progress, for: id) }
                }
                change { library in
                    let isWhole = isDue && result.knowsAccounts
                    library.file(mail: result.events, from: id, isWhole: isWhole)
                    if isWhole { library.updateSource(id) { $0.completeThrough = today } }
                }
                guard let last = result.lastActive else { throw SourceNotice(errorDescription: AppleMail.Failure.empty.errorDescription) }
                if Day(last) < today.adding(days: -3) {
                    throw SourceNotice(errorDescription: "Nothing new in Mail since \(Day(last).label(relativeTo: today)). Open Mail so it can catch up.")
                }
                #else
                throw MissingSecret()
                #endif
            case .bank:
                guard let access = URL(string: secret) else { throw MissingSecret() }
                try await checkBank(source, access: access)
            case .file: break
            }
            finish(id, at: started)
        } catch let notice as SourceNotice {
            finish(id, at: started, problem: notice.errorDescription, trouble: .notice)
        } catch {
            // The person signed in again meanwhile, so this is about the old password.
            if let used, let current = try? secrets.secret(for: source.secretName), current != used { return await check(id) }
            let isRecent = (source.lastChecked ?? .distantPast) > Date.now.addingTimeInterval(-3 * 24 * 3600)
            if Self.isOffline(error), isRecent {
                // A laptop without a connection for a day is nothing to warn about, unless the person just asked.
                if asked.contains(id) { message = error.localizedDescription }
                finish(id, at: nil, problem: source.problem, trouble: source.trouble)
            } else {
                finish(id, at: nil, problem: error.localizedDescription, trouble: Self.needsSignIn(error) ? .signIn : .failed)
                // Half read: the next visit goes on, without waiting an hour.
                if Self.isOffline(error), source.kind.isGoogle { failures[id] = nil }
            }
        }
        await find()
    }

    /// A certificate that can't be trusted is a `URLError` too, and that one matters right away.
    private static func isOffline(_ error: any Error) -> Bool {
        let codes: [URLError.Code] = [
            .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive
        ]
        return (error as? URLError).map { codes.contains($0.code) } ?? (error as? MailFailure == .unreachable)
    }

    private static func needsSignIn(_ error: any Error) -> Bool {
        error is MissingSecret || error as? MailFailure == .signInRefused || error as? AppleMail.Failure == .noAccess || error as? SimpleFINClient.Failure == .accessRemoved
            || [.signedOut, .notAllowed].contains(error as? GoogleSignIn.Failure)
    }

    private struct MissingSecret: LocalizedError {
        var errorDescription: String? { "Tally no longer has the password for this." }
    }

    /// The check worked, but there is something for the person to do.
    private struct SourceNotice: LocalizedError { let errorDescription: String? }

    private func report(_ progress: MailScanner.Progress, for id: UUID, perMinute: Int? = nil) {
        // A late report must not bring a finished check back to life.
        guard activity[id] != nil, progress.total > 0 else { return }
        var text = "Reading \(progress.read) of \(progress.total) billing emails"
        if let perMinute, case let minutes = (progress.total - progress.read) / perMinute, minutes > 1 { text = "About \(minutes) minutes left" }
        activity[id] = Activity(text: text, fraction: Double(progress.read) / Double(progress.total))
    }

    private func finish(_ id: UUID, at date: Date?, problem: String? = nil, trouble: Source.Trouble? = nil) {
        activity[id] = nil
        asked.remove(id)
        failures[id] = date == nil ? .now : nil
        change { library in
            library.updateSource(id) { source in
                if let date { (source.lastChecked, source.readSoFar) = (date, nil) }
                (source.problem, source.trouble) = (problem, trouble)
            }
        }
    }

    // MARK: Names Tally doesn't know

    private static let claudeKey = "claude"

    func useClaude(key: String) throws {
        try secrets.save(key.trimmingCharacters(in: .whitespacesAndNewlines), for: Self.claudeKey)
        change { $0.settings.asksClaude = true }
        Task { await lookUpNames() }
    }

    func stopUsingClaude() {
        try? secrets.remove(Self.claudeKey)
        lookupProblem = nil
        change { $0.settings.asksClaude = false }
    }

    private func lookUpNames() async {
        guard isSample == false, isLookingUpNames == false else { return }
        isLookingUpNames = true
        defer { isLookingUpNames = false }
        let era = era

        if library.settings.asksClaude {
            let names = library.unknownMerchants(on: today, includingGuesses: true)
            do {
                guard let key = try secrets.secret(for: Self.claudeKey) else { throw ClaudeLookup.Failure.badKey }
                if names.isEmpty == false {
                    let answers = try await ClaudeLookup(key: key).identify(names)
                    guard era == self.era else { return }
                    change { $0.file(answers) }
                    await find()
                }
                lookupProblem = nil
            } catch {
                lookupProblem = error.localizedDescription
            }
        }
        let names = library.unknownMerchants(on: today).prefix(40)
        guard names.isEmpty == false else { return }
        let answers = await DeviceLookup().identify(Array(names))
        guard answers.isEmpty == false, era == self.era else { return }
        change { $0.file(answers) }
        await find()
    }
}

private extension Source {
    static let googlePrefix = "google."

    /// What its password or key is saved under. Google's can be told from the rest
    /// without the list, so erasing one that can't be read still cancels them.
    var secretName: String { (kind.isGoogle ? Self.googlePrefix : "") + id.uuidString }
}

extension Source.Kind {
    var isGoogle: Bool { if case .google = self { true } else { false } }
}

/// Everything the screens show that takes adding up, worked out once per change.
struct Overview {
    let currency: String
    let subscriptions: Decimal
    let subscriptionCount: Int
    /// How many of those add nothing to the total, because nobody has said what they cost.
    let unpricedCount: Int
    let billCount: Int
    /// Monthly totals by currency. Tally doesn't guess exchange rates.
    let subscriptionTotals: [String: Decimal]
    let billTotals: [String: Decimal]
    let otherCurrencies: [String: Decimal]
    let questions: [Plan]
    let notices: [Notice]
    let nextMonth: [Library.Due]
    let history: [Library.Month]

    init(_ library: Library, on today: Day) {
        currency = library.mainCurrency
        let totals = library.monthlyTotals(bills: false, on: today)
        subscriptionTotals = totals
        billTotals = library.monthlyTotals(bills: true, on: today)
        subscriptions = totals[currency] ?? 0
        otherCurrencies = totals.filter { [currency] in $0.key != currency && $0.value > 0 }
        let running = library.plans.filter { $0.isRunning(on: today) }
        subscriptionCount = running.count { $0.isBill == false }
        unpricedCount = running.count { $0.isBill == false && $0.amount == nil }
        billCount = running.count { $0.isBill }
        questions = library.questions(on: today)
        notices = library.notices(on: today)
        // As long as the longest month, so one that was charged today still shows
        // when it comes back. A monthly one due today counts once.
        let monthOn = today.adding(months: 1)
        var seen: Set<UUID> = []
        nextMonth = library.due(from: today, through: today.adding(days: 31), today: today).filter { seen.insert($0.plan.id).inserted || $0.plan.cadence.months == nil || $0.day < monthOn }
        history = library.history(months: 12, today: today)
    }
}
