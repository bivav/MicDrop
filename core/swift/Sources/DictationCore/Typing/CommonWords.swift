import Foundation

/// Everyday chat English, written by hand for this app: which words are common, and what tends to follow what.
/// It only has to be good enough to start with; what the user types soon counts for more.
enum CommonWords {
    /// Most common first.
    private static let list = """
    the to and a of i you is it in that for on me my be have with are this not but was we so do at just can if \
    your what all like no yes will get know go up out there when or how from one time about he she they good don't \
    it's i'm now see think an as want would need am going him her them love some more then really here please \
    thanks thank back let today tomorrow because come make why work too our has had did should could been who where \
    that's sorry also still right well much sure way home way day night next week let's take tell something only by \
    any new very great than over say people off nice down which last can't i'll i've hey hi hello okay ok yeah after \
    before little again got us send call phone hope feel find even look talk always never maybe already later soon \
    first thing things things lot give help long wait doing done said morning evening tonight happy better best \
    birthday money food eat dinner lunch coffee friend friends family mom dad brother sister baby everyone someone \
    anything everything nothing two three few many other another every most big bad same old man guys girl boy \
    meet meeting office job school class house room car bus train city place place world life year month \
    monday tuesday wednesday thursday friday saturday sunday weekend minute minutes hour hours days weeks months years \
    you're we're they're he's she's what's there's here's who's i'd you'd we'd you'll we'll they'll it'll didn't doesn't \
    isn't wasn't won't wouldn't couldn't shouldn't haven't hasn't hadn't aren't weren't ain't you've we've they've \
    gonna wanna gotta lol haha u ur btw idk omg pls plz thx ya nah yep nope hmm wow cool awesome amazing beautiful \
    perfect fine busy free ready late early sleep sleeping bed wake tired sick hungry bored excited worried sad angry \
    into through around between while until since without during against under both each such those these their his its \
    whole half part side end start stop open close leave leaving left stay staying coming came went gone being \
    put keep pick buy bought sell pay paid try trying use using show watch watching listen play playing read write run \
    walk drive driving sit stand turn move bring brought ask asked answer question check checking change remember \
    forget forgot forgotten believe understand mean means guess care miss missed missing join finish finished \
    start started happen happened happening working looking getting making taking talking thinking saying telling \
    message messages email text picture pictures photo photos video screenshot screen link website app number address \
    file document computer laptop internet wifi charger battery account password code game movie music song book news \
    shopping shop store market restaurant hotel airport flight ticket trip travel holiday vacation party wedding \
    doctor hospital medicine weather rain cold hot warm summer winter water tea milk chicken rice pizza \
    actually probably definitely literally basically exactly especially usually finally quickly easily together \
    almost enough though although however anyway instead else otherwise rather quite pretty super kind sort \
    important interesting different difficult easy hard possible impossible real true wrong correct okay clear quick \
    idea problem problems reason point plan plans project report update details information issue list order price cost \
    team manager boss client customer company business interview schedule appointment available confirm confirmed \
    definitely received receive sent sending shared share attached attachment request review approve approved \
    tomorrow's today's yesterday afternoon noon midnight anytime sometime sometimes everyday whenever wherever whatever \
    anyone somebody nobody everybody myself yourself himself herself themselves ourselves self own \
    hold waiting careful drop dropped luck congratulations congrats welcome bro dude buddy dear sir miss honey babe \
    small large high low short tall young full empty fast slow far near inside outside front behind above below \
    left right north south east west road street door window kitchen table chair floor bathroom clothes shoes bag \
    four five six seven eight nine ten hundred thousand second seconds once twice \
    google facebook instagram whatsapp youtube netflix zoom iphone english nepali hindi \
    able accept across add age ago agree air alone along alright amount apparently appreciate area arrive arrived \
    away became become begin behave bit black blue body bought break bring broke build building cannot case cause \
    certain chance choose clean comes common complete completely consider continue couple course create cut dark date \
    dead deal death decide decided depends die dinner does dog cat drink dream during early earlier earth eating \
    either enjoy entire environment ever example expect expensive cheap experience explain eye eyes face fact fall \
    fight fill fix fixed follow forever form forward found fun funny future gave general god goes government group \
    grow hair hand hands hang hate head health hear heard heart heavy held hit human husband wife idea imagine \
    immediately including kids kill knew known land language laugh law lead learn learned less letter level light line \
    live lives living local lose lost lots loud lucky main making matter may might mind mine moment mother father moved \
    must name nature necessary nervous normal note notice offer often online opinion opportunity opposite outside pain \
    paper parents park party pass past peace perhaps person personal piece poor position power practice present president \
    press private promise proper proud public pull push quality quiet reach realize realise recently recommend red green \
    relationship relax rest result return ride ring safe safety save saw science search seat seem seems seen send \
    separate serious seriously service set several sex shall shit damn fuck shower shut sick sign simple simply single \
    situation size skin sky social society son daughter sound space speak special speed spend spent spring star state \
    step story strange strong student study studying stuff stupid subject success successful suddenly suggest suggestion \
    support suppose supposed surprise sweet system taken teach teacher team test themselves therefore third thought \
    threw throw till tiny top total touch towards town train tree trouble trust truth type uncle aunt unless until \
    upset usual value view visit voice wall war wash waste wear wearing weekend weight weird white wide win wish within \
    woman women men children child wonder wonderful word words worry worse worst worth written yet yours
    """
    /// word: the words that most often follow it.
    private static let pairList = """
    i: am have think don't was will
    i'm: going not so on just at
    i'll: be call let send see get
    i've: been got already seen
    i'd: love like be
    you: are can have know want doing
    you're: welcome right the not
    we: can are should have need will
    we're: going not on
    they: are have were said
    he: is was said has
    she: is was said has
    it: is was will looks would
    it's: a not the ok okay fine
    that: is was i you would
    that's: great fine a not what why
    this: is week one weekend morning
    these: are days things
    those: are
    there: is are was will
    there's: a no
    what: are is do time about
    what's: up the your happening
    where: are is do did
    when: are you is do i
    who: is are was
    why: are not do is don't
    how: are is about do was much
    how's: it everything the
    are: you we they not
    am: i not going on
    is: it the that this not a
    was: a the not just it
    were: you not going
    be: there back a able late careful
    been: a there so
    do: you we not it i
    don't: know worry have want think forget
    didn't: know get see have
    doesn't: matter work have
    can't: wait believe find do
    won't: be
    did: you it he she
    does: it that he
    can: you i we be do
    could: you be we have
    would: be you love like
    should: be we i have
    will: be do you let not
    let: me us you them
    let's: go do see meet talk
    want: to me a
    need: to a you help
    have: a to you been the
    has: been to a
    had: a to been
    going: to on home out
    gonna: be go
    wanna: go come
    got: it a to the
    get: back it a the some
    go: to back home out for
    come: to back here home over
    coming: to back home over
    see: you if the it
    talk: to later soon about
    call: me you back
    called: me you
    send: me you it the
    sent: you it me
    tell: me him her them
    told: me you him her
    give: me you it a
    take: care a it the
    make: sure it a
    look: at forward like
    looking: forward for at good
    looks: like good great
    feel: like better free good
    think: so i it we about
    know: if what that how
    hope: you so everything it
    love: you it to this
    miss: you
    thank: you god
    thanks: for a so
    please: let send call don't
    sorry: for about i to
    good: morning night luck idea to
    great: job idea to thanks
    nice: to one day
    happy: birthday to new
    have: a to you been
    how: are is about
    see: you if
    so: much i we sorry good
    very: much good nice
    too: much late many
    much: better as more
    just: a got wanted in checking
    really: good want like nice
    still: not have waiting in
    not: sure a yet going the
    no: problem worries one need
    yes: please i we
    yeah: i that sure it
    ok: i thanks let
    okay: i thanks let
    sure: i thing no
    hey: how are what
    hi: there how
    hello: how there
    good: morning night luck
    on: the my way time
    in: the a my an
    at: the home work least
    to: the be get go do see
    for: the you me a your
    of: the course my it
    with: you me the my
    from: the my work home
    about: the it that you
    by: the
    and: i the then you
    but: i it the not
    or: not something
    if: you i we it possible
    because: i of it the
    as: well soon a
    the: same way first best other
    a: lot few bit good little
    my: way phone mom friend
    your: time phone help
    our: meeting team
    their: own
    out: of for
    up: to for with
    back: to home in
    home: now and
    now: i and
    then: i we you
    after: the that work
    before: the that you
    tomorrow: morning at evening
    today: is i and
    tonight: at
    last: night week time year
    next: week time month year
    this: week is weekend
    all: the good of day
    any: time other update
    some: time of more
    more: than time
    one: of more day
    first: time of
    same: here time thing
    each: other
    other: than day
    few: days minutes
    long: time as
    late: for today
    way: to home
    time: to for is
    day: and today
    morning: i and
    week: and
    work: on today tomorrow and
    able: to
    trying: to
    try: to it again
    forget: to about
    remember: to when
    used: to
    supposed: to
    waiting: for
    wait: for a until
    excited: to for
    interested: in
    depends: on
    listen: to
    worry: about
    kind: of
    lot: of
    lots: of
    part: of
    instead: of
    most: of
    let's: go do
    right: now away
    pretty: good much
    pick: up you
    wake: up
    hang: out
    figure: out
    check: it the out
    help: me you with
    ask: him her you
    meet: you up at
    leave: at now
    free: time today tomorrow
    ready: to for
    how's: it everything
    """

    /// Lowercased word → place in the list, 0 the most common.
    static let rank: [String: Int] = {
        var rank: [String: Int] = [:]
        for word in list.split(whereSeparator: \.isWhitespace).map(String.init) where rank[word] == nil { rank[word] = rank.count }
        return rank
    }()

    static let following: [String: [String]] = {
        var following: [String: [String]] = [:]
        for line in pairList.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            for next in parts[1].split(separator: " ").map(String.init) where following[key]?.contains(next) != true {
                following[key, default: []].append(next)
            }
        }
        return following
    }()

    /// dont → don't, for every word above with an apostrophe.
    static let contractions: [String: String] = Dictionary(
        rank.keys.filter { $0.contains("'") }.map { ($0.replacingOccurrences(of: "'", with: ""), $0) }, uniquingKeysWith: { a, _ in a })
    /// Without the apostrophe these are everyday words too, so the contraction is only a second guess.
    static let ambiguousContractions: Set<String> = ["its", "well", "were", "hell", "shell", "wed", "shed"]

    /// What to offer at the start of a sentence, and after a word nothing is known about.
    static let starters = ["i", "the", "you", "it", "we"]
    static let anywhere = ["the", "to", "and", "i", "is"]

    /// 1 for the most common word down to 0 for one not in the list.
    static func commonness(_ word: String) -> Double {
        rank[word].map { 1 - 0.8 * Double($0) / Double(rank.count) } ?? 0
    }

    /// Always written this way.
    static func written(_ word: String) -> String {
        if word == "i" || word.hasPrefix("i'") { return "I" + word.dropFirst() }
        return properNames[word] ?? word
    }
    private static let properNames: [String: String] = Dictionary(uniqueKeysWithValues:
        ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "Google", "Facebook", "Instagram",
         "WhatsApp", "YouTube", "Netflix", "Zoom", "iPhone", "English", "Nepali", "Hindi"].map { ($0.lowercased(), $0) })
}
