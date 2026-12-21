/// The words people really search emoji by, on top of the names Unicode gives them ("lol" isn't in any name).
///
/// Written by hand. One row is `word, another word, a phrase: emoji`, best match first; each word is in one row
/// only. A row for a person covers their gendered versions too (🧑‍🍳 also finds 👩‍🍳 and 👨‍🍳, 🤷 also 🤷‍♀️ and 🤷‍♂️).
enum EmojiKeywords {
    static let rows = """
        lol, haha, hahaha, hehe, laugh, laughing, lmao, rofl, funny, hilarious: 😂 🤣 😆 😹 😅 💀 😄
        dead, dying, death: 💀 ☠️ 😵 ⚰️ 🪦
        rip: 🪦 🕊️ 🙏 ⚰️
        happy, glad, joy: 😊 😄 😀 😃 😁 😺
        smile, smiling: 😊 🙂 😄 😀 😁 ☺️ 😃
        grin: 😁 😀 😄 😆 😸
        wink, flirt: 😉 😜 😏 😘
        love, maya, pyar: ❤️ 😍 🥰 😘 💕 💖 🫶 💘 💑 🤟 😻
        ily: 🤟 ❤️ 😘 🥰 🫶
        heart, hearts: ❤️ 🩷 🧡 💛 💚 💙 🩵 💜 🖤 🤍 🤎 🩶 💕 💖 💗 💓 💞 💘 💝 🫶 ❣️ 😍 🥰 ♥️
        heartbreak, heartbroken, breakup: 💔 😭 ❤️‍🩹
        heal, healing: ❤️‍🩹 🩹
        crush, romance, romantic: 😍 🥰 🌹 💘 😳 💑
        kiss, kisses, mwah, muah, xoxo: 😘 💋 😗 😚 😙 💏 😽
        hug, hugs, cuddle: 🤗 🫂 🧸
        cute, adorable, aww: 🥰 🥺 ☺️ 🐶 🐱 🧸
        wow, omg, amazing, shocked, surprised: 😮 😱 🤯 😲 🤩 😳
        mindblown, mind blown: 🤯
        star eyes, starstruck, excited: 🤩 🥳 😆
        cool, swag: 😎 🆒 🤙 🕶️
        sad, unhappy, upset, dukhi: 😢 😞 😔 😭 🙁 ☹️ 🥺 😿 💔
        cry, crying, sob, tears: 😭 😢 🥲 😿 🥹
        sorry, apology, maaf: 🙏 🥺 😔 🙇 😞
        miss, miss you: 🥺 😢 😔 💔
        lonely, alone: 😔 🥺 😞 👤
        angry, mad, furious, rage, ris: 😡 😠 🤬 😤 👿 💢
        annoyed, irritated: 😒 🙄 😑 😤
        swear, cursing, wtf: 🤬 🤯 😳
        fuck, middle finger: 🖕 🤬
        frustrated, ugh: 😩 😫 😤 😣 🤦
        scared, afraid, fear, terrified, dar: 😱 😨 😰 🫣 👻
        nervous, anxious, worried, stress, stressed: 😰 😬 😥 😟 😓
        phew, relief: 😮‍💨 😅 😌
        sigh: 😮‍💨 😔 😩
        awkward, cringe, yikes, oops: 😬 😅 🫣 🫠 🤦
        shy, blush, embarrassed: 😊 ☺️ 😳 🙈 🫣 🥰
        hide, peek, peekaboo: 🫣 🙈
        think, thinking, hmm, wonder, confused: 🤔 🧐 😕 🤨 😵‍💫
        doubt, suspicious, really, sus: 🤨 🧐 😒 👀
        eyeroll, eye roll, whatever: 🙄 😒
        bored, boring, meh: 😐 😑 🥱 😒 🫤
        silly, goofy, crazy, joking, jk: 🤪 😜 😝 😛 🙃 🤡
        sarcasm, irony: 🙃 🙄 😏
        smirk, sassy: 😏 💅 😼
        shush, quiet, silence, secret: 🤫 🤐 🙊 🤭
        gossip: 🤭 👀 🗣️ ☕️
        lie, liar: 🤥 🧢
        cap, hat: 🧢 🎩 👒 🎓 🤠
        nerd, smart, clever, genius: 🤓 🧠 🧐 💡
        fool, joker: 🤡 🃏 🤪
        tired, exhausted, thakyo: 😩 😫 🥱 😴 😪 🫩
        sleep, sleepy, asleep, zzz, sutne: 😴 💤 😪 🥱 🛌 🛏️
        good night, gn, night, bedtime: 🌙 😴 🌃 💤 🌌 ⭐️ 🛌
        good morning, gm, morning: 🌅 ☀️ 🌞 ☕️ 🌄 🥱
        sick, ill, unwell, fever, flu, bimar: 🤒 🤢 🤧 😷 🤮 🤕 🌡️
        vomit, puke, gross, disgusting, eww: 🤮 🤢 🤧
        cough, sneeze, allergy: 🤧 😷
        hurt, injury, pain, ouch, headache: 🤕 🩹 😣 😖
        covid, virus, germs: 🦠 😷 🤒
        hot, sweating, garmi: 🥵 🔥 ☀️ 🌶️ ♨️ 😓
        cold, freezing, chilly, jado: 🥶 ❄️ ☃️ 🧊 🤧
        drunk, tipsy: 🥴 🍻 🍺 😵‍💫
        yum, yummy, tasty, delicious, mitho: 😋 🤤 😍 👌
        hungry, eat, food, khana, dinner, lunch: 🍽️ 🍛 😋 🤤 🍔 🍕 🍜 🍲 🥗 🥘
        breakfast: 🍳 🥞 🥐 🥓 🥣 ☕️ 🧇
        money, cash, rich, paisa, salary: 💰 💵 💸 🤑 🪙 💳 🏦 💴 💶 💷
        pay, payment, bill, spend: 💸 💳 💵 🧾
        rupee: 💰 🪙 💵
        devil, evil: 😈 👿 👹
        angel, innocent, blessed: 😇 👼 🙏
        monster: 👹 👺 👾 🧌 🧟
        poop, poo, shit, crap: 💩 🚽
        alien, ufo: 👽 🛸 👾
        robot, ai, bot: 🤖
        halloween, spooky, boo: 🎃 👻 🦇 🕸️ 🧛 🧟
        hi, hello, hey, bye, goodbye, wave: 👋 🙋 🤗 😊
        namaste, namaskar: 🙏 😊 🪷
        thanks, thank you, ty, thx, tysm, dhanyabad, grateful: 🙏 🫶 🤗 😊 ❤️ 💐
        please, pls, plz, beg: 🙏 🥺
        pray, prayer, bless, amen, puja: 🙏 🛐 🪔 📿 😇
        yes, yep, yeah, agree, approve: 👍 ✅ 👌 🙆 💯 🙂‍↕️
        no, nope, nah, disagree: 👎 ❌ 🙅 🚫 🙂‍↔️
        nod: 🙂‍↕️
        ok, okay, fine, alright, huncha: 👌 👍 🆗 🙆 ✅
        thumbs, thumb: 👍 👎
        like: 👍 ❤️ 👌
        dislike, bad: 👎 😒 ❌
        good, great, nice, ramro, perfect, excellent: 👍 👌 💯 👏 🤩 ✨ 😊
        well done, bravo, applause, clap, clapping, kudos: 👏 🙌 👍 🎉 🏆
        congrats, congratulations, badhai, celebrate, celebration, yay, hooray: 🎉 🥳 🎊 👏 🙌 🍾 🥂 🎆 💐
        party: 🥳 🎉 🎊 🪩 🍾 🎈 💃 🕺 🍻 🎂
        birthday, happy birthday, bday, hbd, janmadin: 🎂 🥳 🎉 🎁 🎈 🍰 🧁 🎊
        gift, present: 🎁 🎀 🛍️ 💝
        surprise: 🎁 😮 🎉 🥳
        cheers, toast: 🥂 🍻 🍷 🍺 🍾
        new year: 🎆 🎉 🥳 🎇 🍾 🥂
        festival, dashain: 🪁 🪔 🎉 🎡 🐐 🙏
        tihar, diwali, deepawali: 🪔 🎆 🎇 🎉 🏵️ ✨
        holi: 🎨 🌈 🎉 💦
        eid, ramadan: 🌙 🕌 🤲 🐐 ☪️
        christmas, xmas: 🎄 🎅 🤶 🎁 ❄️ 🦌 ⛄️
        easter: 🐣 🐰 🥚 🐇
        valentine: 💘 🌹 💝 💌 ❤️ 🍫
        wedding, marriage, married, bihe: 💒 👰 🤵 💍 🎊 💐
        engaged, engagement, proposal: 💍 💑 🥂
        fire, lit, aago: 🔥 ❤️‍🔥 🚒 🧯 💥
        hundred, 100: 💯
        strong, strength, muscle, gym, workout, fitness, exercise: 💪 🏋️ 🦾 🏃 🧘 🤸
        fist, punch, fistbump: 👊 ✊ 🤛 🤜 🥊
        deal, handshake, agreement, partnership: 🤝 👌 ✍️
        peace: ✌️ ☮️ 🕊️
        luck, good luck, lucky, fingers crossed, hope: 🤞 🍀 🙏 🧿
        rock on, rock, metal: 🤘 🎸 🪨 🗿
        call me, shaka: 🤙 📞 📱
        point, pointing: 👉 👈 👆 👇 ☝️ 🫵
        you: 🫵 👉
        high five, highfive, stop hand: ✋ 🙌 🤚
        stop, wait, halt: ✋ 🛑 ⛔️ 🚫
        chef kiss, italian: 🤌 🇮🇹 😘
        salute, respect, sir: 🫡 🙇
        look, looking, watching, see, see you: 👀 👁️ 🧐 🔍
        shrug, idk, dunno, dont know: 🤷 😕 🫤
        facepalm, face palm, smh: 🤦 😑 🙄
        nails, manicure, slay: 💅 ✨
        lips: 👄 💋 🫦 💄
        makeup, beauty: 💄 💅 💋 🪞
        selfie, photo, picture, pic: 📸 🤳 📷 🖼️
        dance, dancing, nach: 💃 🕺 👯 🩰 🪩
        run, running, late, hurry, rush: 🏃 💨 ⏰ 👟
        walk, walking: 🚶 👣 👟 🥾
        yoga, meditate, meditation, relax, calm: 🧘 😌 💆 🪷 🧖
        massage, spa, sauna: 💆 🧖 🛀 💅
        haircut, salon, barber: 💇 💈 ✂️
        family, parents, pariwar: 🧑‍🧑‍🧒 🧑‍🧑‍🧒‍🧒 🧑‍🧒 🧑‍🧒‍🧒 🏠 ❤️
        couple, relationship: 💑 👫 👩‍❤️‍👨 💏 👭 👬 👩‍❤️‍👩 👨‍❤️‍👨
        friends, friend, bff, sathi, buddies: 👯 🤝 🫂 👭 👬 👫 🤗
        mom, mum, mother, aama: 👩 🤱 👩‍🍼 🤰 💐
        dad, father, papa, buwa: 👨 👨‍🍼 👴
        grandma, grandmother, hajuraama: 👵
        grandpa, grandfather, hajurbuwa: 👴
        kid, kids, children: 🧒 👧 👦 👶 🚸
        baby, newborn, infant: 👶 🍼 👼 🚼 🤱
        pregnant, pregnancy, expecting: 🤰 🫄 🤱 👶
        people, group, team: 👥 🧑‍🧑‍🧒‍🧒 👯 🤝
        king, prince: 🤴 👑 🫅
        queen, princess: 👸 👑 🫅
        beard: 🧔
        bald: 🧑‍🦲
        blonde: 👱
        cook, chef: 🧑‍🍳 🍳 🔪 🥘
        doctor, nurse, medic: 🧑‍⚕️ 🩺 🏥 💊 💉
        farmer, farming, kisan: 🧑‍🌾 🚜 🌾 🌱
        teacher, professor, guru: 🧑‍🏫 📚 🍎 🏫
        student, graduate, graduation, degree: 🧑‍🎓 🎓 📚 🎒
        singer, rockstar, karaoke, sing, singing: 🧑‍🎤 🎤 🎶 🎙️
        artist, painter, art, paint, painting: 🎨 🧑‍🎨 🖌️ 🖼️
        engineer, mechanic, plumber, repair, fix: 🔧 🧑‍🔧 🛠️ 🪛 🔨 🧰
        scientist, science, lab, chemistry: 🧑‍🔬 🔬 🧪 ⚗️ 🥼 🧬
        coder, coding, programmer, developer, code, hacker: 🧑‍💻 💻 🖥️ ⌨️ 🐛
        firefighter, fireman: 🧑‍🚒 🚒 🔥
        pilot: 🧑‍✈️ ✈️
        astronaut, space: 🧑‍🚀 🚀 🪐 🌌 👽 🛸 🛰️ ⭐️
        judge, law, lawyer, court, justice: 🧑‍⚖️ ⚖️ 🏛️
        police, cop, prahari: 👮 🚓 🚨 🚔
        builder, construction: 👷 🏗️ 🚧 🦺
        detective, spy, investigate: 🕵️ 🔎 🔍
        santa: 🎅 🤶 🧑‍🎄
        wizard, witch, magic, magician: 🧙 🪄 ✨ 🔮
        hero: 🦸 💪
        villain: 🦹 😈
        mermaid: 🧜
        work, office, job, business, kaam: 💼 🧑‍💼 🏢 💻 👔 📈
        meeting: 🧑‍💼 📅 👥 💼 🤝
        busy, deadline: ⏰ 💼 🏃 😫 📅
        study, studying, homework, exam, learn, padhai: 📚 📖 ✍️ 📝 🤓 🧠
        write, writing, sign, signature: ✍️ 📝 🖊️ ✏️ 🖋️
        read, reading, novel: 📖 📚 🤓
        idea, tip: 💡 🤔 🧠 ✨
        dog, puppy, doggo, kukur: 🐶 🐕 🐩 🦮 🐾 🐕‍🦺
        cat, kitty, kitten, biralo, meow: 🐱 🐈 🐈‍⬛ 😺 😻 🐾
        pet, pets, paw: 🐾 🐶 🐱 🐹 🐰
        bunny: 🐰 🐇
        bear, teddy: 🐻 🧸 🐼 🐻‍❄️ 🐨
        polar bear: 🐻‍❄️
        monkey, bandar: 🐵 🐒 🙈 🙉 🙊
        cow, gai: 🐮 🐄 🐂
        buffalo, bhaisi: 🐃
        goat, greatest, bakhra: 🐐
        pig: 🐷 🐖 🐽
        horse, ghoda: 🐴 🐎 🏇 🎠
        chicken, hen, kukhura: 🐔 🐓 🍗 🐤 🐣
        bird, chara: 🐦 🐤 🦜 🕊️ 🦅 🦉
        crow, raven: 🐦‍⬛
        phoenix: 🐦‍🔥
        rhino, gaida: 🦏
        hippo: 🦛
        tiger, bagh: 🐯 🐅
        lion, singha: 🦁
        elephant, hatti: 🐘 🦣
        yak, bull: 🐂 🐃 🦬
        yeti, bigfoot: 🫈 ❄️ 👣
        dinosaur, dino, trex: 🦖 🦕
        snake, sarpa: 🐍
        fish, machha: 🐟 🐠 🎣 🐡 🍣
        bee, honey, maha: 🐝 🍯
        insect, bugs: 🐛 🐞 🐜 🪲 🦗 🦟 🪳
        ladybug, ladybird: 🐞
        animal, animals, zoo: 🐾 🦁 🐘 🦒 🦓 🐒 🦏 🐅
        flower, flowers, phool, bloom: 🌸 🌹 🌺 🌻 🌼 🌷 💐 🪷 🏵️ 🥀 🪻
        marigold: 🏵️ 🌼
        rhododendron, laligurans: 🌺
        tree, forest, rukh, nature, jungle: 🌳 🌲 🌴 🎄 🌿 🍃 🏞️
        plant, plants, garden: 🌱 🪴 🌿 🌵 🏡
        leaf, leaves, autumn, fall: 🍂 🍁 🍃 🌿
        weed: 🌿 🍃 🚬
        sun, sunny, summer, gham: ☀️ 🌞 😎 🌤️ 🌅 ⛱️ 🏖️
        spring: 🌸 🌷 🌱 🐣 🦋
        winter, snow, snowing, hiu: ❄️ ⛄️ ☃️ 🌨️ 🏔️ 🧣 ⛷️
        rain, rainy, raining, monsoon, pani paryo: 🌧️ ☔️ 🌦️ ⛈️ ☂️ 💧
        storm, thunder, lightning, bolt: ⛈️ ⚡️ 🌩️ 🌪️
        weather, cloudy: 🌤️ ⛅️ ☁️ 🌧️ ☀️ ❄️ 🌦️ 🌥️
        wind, windy: 💨 🌬️ 🍃 🪁
        tornado, hurricane, typhoon: 🌪️ 🌀
        moon, jun: 🌙 🌕 🌝 🌚 🌛 🌑
        star, stars, tara: ⭐️ 🌟 ✨ 🌠 💫 🤩
        wish: 🌠 🙏 🤞 🪔
        sparkle, shiny, magical, clean: ✨ 🧹 🧼 🌟 💎
        earth, world, planet, global: 🌍 🌎 🌏 🌐 🪐 🗺️
        water, pani, drink water: 💧 💦 🚰 🌊 🥤
        sea, ocean, waves: 🌊 🏖️ 🐚 🐠 ⛵️
        beach, vacation, holiday, chutti: 🏖️ 🏝️ 🌴 ✈️ ⛱️ 👙 😎 🌊
        mountain, himalaya, himal, everest, pahad: 🏔️ ⛰️ 🗻 🧗
        hike, hiking, trek, trekking: 🥾 🎒 ⛰️ 🏔️ 🧗 🏕️
        camp, camping: 🏕️ ⛺️ 🔥
        boom, explosion, explode: 💥 💣 🧨 🤯
        fruit, fruits, phalphul: 🍎 🍌 🍇 🍓 🍊 🍉 🥭 🍍 🍑 🍒 🥝 🍐
        apple, syau: 🍎 🍏
        orange, suntala: 🍊 🧡 🟠 🟧 🔶
        mango, aap: 🥭
        lime: 🍋‍🟩 🍋
        eggplant, brinjal: 🍆
        butt, booty, bum: 🍑
        corn, makai: 🌽 🍿
        chili, chilli, spicy, piro, khursani: 🌶️ 🥵 🔥
        vegetable, vegetables, veg, vegan, vegetarian, tarkari: 🥦 🥕 🥬 🥗 🥒 🍆 🌽
        salad, healthy, diet: 🥗 🥦 🥑 💪
        rice, bhat, dal bhat, curry: 🍛 🍚 🌾 🍙
        noodles, chowmein, ramen, chau chau, soup, thukpa: 🍜 🍝 🍲 🥡 🥣
        pasta: 🍝
        momo, momos, dumplings: 🥟
        pizza: 🍕
        burger, cheeseburger, fast food, junk food: 🍔 🍟 🌭 🍕
        fries, chips: 🍟
        meat, mutton, masu, bbq, steak: 🍖 🥩 🍗 🔥
        roti, naan, chapati: 🫓
        toast bread, loaf: 🍞
        egg, eggs, anda: 🥚 🍳 🪺
        prawn: 🦐 🍤
        popcorn, movie, movies, film: 🍿 🎬 🎥 🎞️ 🎦
        dessert, sweets, sweet, mithai: 🍰 🍩 🍪 🍫 🍬 🍭 🍨 🧁 🍮 🍯
        cake: 🎂 🍰 🧁
        chocolate: 🍫 🍩 🍪
        donut: 🍩
        icecream, ice cream: 🍦 🍨 🍧
        coffee, cafe, latte, espresso: ☕️ 🧋 🫖
        tea, chai, chiya: 🍵 ☕️ 🫖 🧋
        boba: 🧋
        milk, dudh: 🥛 🍼 🐄
        juice, soda, coke, cola, smoothie: 🧃 🥤 🍹 🧋
        beer, beers, pub: 🍺 🍻
        wine: 🍷 🍾 🍇
        champagne: 🍾 🥂
        whiskey, whisky, raksi, rum: 🥃 🍶 🍸
        cocktail, bar, drinks, drink, alcohol: 🍹 🍸 🍻 🍺 🥂 🍷 🥃 🥤
        football, soccer, goal, futsal: ⚽️ 🥅 🏈 🏟️
        cricket: 🏏 🦗
        ping pong, tt: 🏓
        sports, sport, game, games: 🎮 ⚽️ 🏀 🏏 🏸 🎾 🏐 🎲 🏆
        gaming, gamer, ps5, xbox, playstation: 🎮 🕹️ 👾
        pool, swim, swimming: 🏊 🩱 🌊 🎱
        cycling, bike, cycle: 🚴 🚲 🏍️ 🛵 🚵
        climb, climbing: 🧗 ⛰️
        win, winner, champion, won, victory, jit: 🏆 🥇 ✌️ 🏅 🎉
        gold: 🥇 🏆 🪙 🌟
        silver: 🥈
        bronze: 🥉
        music, song, songs, geet: 🎵 🎶 🎧 🎤 🎸 🎹 🎼
        headphones, listening, listen: 🎧 👂
        madal, drums, drum: 🥁 🪘
        piano: 🎹
        theatre, theater, drama: 🎭 🍿
        ticket, concert, show: 🎫 🎟️ 🎤 🎸
        car, drive, driving, gadi: 🚗 🚙 🏎️ 🚘 🚕
        cab, uber, pathao: 🚕 🚖 🛵 🚗
        rickshaw, tuktuk, tempo: 🛺
        motorbike, motorcycle, scooty: 🏍️ 🛵
        truck, lorry: 🚚 🚛 🛻
        train, rail, subway: 🚆 🚇 🚂 🚄 🚉
        plane, flight, fly, airport, travel, trip: ✈️ 🛫 🛬 🧳 🌍 🗺️ 🛩️
        luggage, packing, suitcase: 🧳 🎒 ✈️
        boat, sail: ⛵️ 🚤 🛶 🚢 🛥️
        petrol, gas, fuel: ⛽️
        traffic, jam: 🚦 🚥 🚗 🛑
        launch, lets go, to the moon: 🚀 🌙
        home, house, ghar: 🏠 🏡 🏘️ 🛖
        city, building, buildings: 🏙️ 🌆 🏢 🌃 🏬
        temple, mandir, pashupati: 🛕 🙏 🪔
        stupa, buddha, buddhist, dharma: ☸️ 🪷 🧘 🙏
        hindu, shiva, aum, om: 🕉️ 🔱 🛕 🙏
        jesus, christian, god: ✝️ ⛪️ 🙏
        muslim, islam, allah: ☪️ 🕌 🤲 🕋
        jewish: ✡️ 🕍 🕎
        phone, mobile, call, calling: 📱 📞 ☎️ 📲 🤙
        text, message, chat, sms, comment: 💬 📱 💭 ✉️
        email, mail, letter, gmail: 📧 ✉️ 📩 📨 💌 📬
        laptop, computer, pc, mac: 💻 🖥️ ⌨️ 🖱️
        internet, wifi, online, website: 🛜 📶 🌐
        battery dead, charge, charging, charger: 🔋 🪫 🔌
        electricity, power, batti, light: 💡 ⚡️ 🔌 🔦
        tv, netflix, telly: 📺 🍿
        video, record, vlog, youtube: 📹 🎥 🎬 📸 ▶️
        news: 📰 🗞️ 📺
        time, clock, samaya: ⏰ 🕐 ⏳ ⌚️ 🕰️ ⏱️
        soon: 🔜 ⏳
        date, calendar, schedule, appointment: 📅 📆 🗓️ ⏰
        pin, location, address, map: 📍 📌 🗺️ 🧭
        search, find: 🔍 🔎 👀
        key, password, locked, security: 🔑 🔒 🔐 🗝️ 🔓
        attach, attachment: 📎
        chart, stocks, growth, profit, increase: 📈 📊 💹 💰
        loss, decrease, crash: 📉 💥
        list, checklist, todo, notes, note: 📝 📋 ✅ 🗒️
        trash, delete, garbage, rubbish, bin, fohor: 🗑️ 🚮 🚯
        shopping, shop, buy, sale, kinmel: 🛒 🛍️ 💳 🏪
        package, parcel, delivery, box: 📦 🚚 🛵
        medicine, pill, tablet, aushadhi: 💊 💉 🩺 🏥
        vaccine, injection, blood: 💉 🩸
        teeth, dentist, brush: 🦷 🪥 😁
        shower, bath, bathe: 🚿 🛁 🛀 🧼
        toilet, washroom, bathroom, loo: 🚽 🚻 🧻 🚾
        cigarette, smoke, smoking, churot: 🚬 🚭 💨
        gun, pistol: 🔫
        knife, khukuri, stab: 🔪 🗡️
        sword, fight, war, battle: ⚔️ 🗡️ 🥊 🤺 🛡️ 🫯
        shoes, sneakers, jutta: 👟 👞 👠 🥾 👢
        heels: 👠
        clothes, shirt, tshirt, luga, outfit: 👕 👗 👚 👖 👔 🧥
        pants, trousers: 👖 🩳
        jacket: 🧥
        sari, saree, kurta: 🥻
        glasses: 👓 🕶️ 🤓
        bag: 👜 🎒 👝 🛍️ 👛 💼
        diamond, jewel: 💎 💍 🔷 🔹 ♦️
        check, done, tick, correct, right, finished: ✅ ✔️ ☑️ 👍
        wrong, cancel, cross, x: ❌ ✖️ ❎ 🚫 ✝️
        warning, alert, caution, danger, careful: ⚠️ 🚨 ☢️ 🚧
        emergency, help, sos: 🆘 🚨 🚑 🙏
        question, what, huh, why: ❓ 🤔 ❔ 🤷 ⁉️
        exclamation, important: ❗️ ‼️ ❕ 📌
        banned, forbidden, prohibited: 🚫 ⛔️ 🔞
        announcement, attention: 📢 📣
        notification, reminder, subscribe: 🔔 ⏰
        mute, silent: 🔇 🔕 🤫
        loud, volume, sound: 🔊 📢 🔉
        next, forward, arrow: ➡️ ⏩️ ⏭️ ⬅️ ⬆️ ⬇️
        repeat, again, refresh, reload: 🔁 🔄 🔃
        play, pause: ▶️ ⏯️ ⏸️
        plus, add: ➕
        minus: ➖
        infinity, forever, infinite: ♾️ 💍
        recycle: ♻️
        number, numbers: 🔢 #️⃣ 1️⃣ 2️⃣ 3️⃣
        red, rato: ❤️ 🔴 🟥 🌹 🍎
        yellow, pahelo: 💛 🟡 🟨 🌻
        green, hariyo: 💚 🟢 🟩 🌿
        blue, nilo: 💙 🔵 🟦 🩵 🔷
        purple, pyaji: 💜 🟣 🟪 😈
        pink, gulabi: 🩷 🌸 💗 🦩
        brown, khairo: 🤎 🟤 🟫 🐻
        black, kalo: 🖤 ⚫️ ⬛️ 🏴 🐈‍⬛
        white, seto: 🤍 ⚪️ ⬜️ 🏳️ 🕊️
        grey, gray: 🩶 🐘
        pride, lgbt, gay: 🏳️‍🌈 🌈
        trans, transgender: 🏳️‍⚧️ ⚧️
        pirate: 🏴‍☠️ 🦜 ☠️
        flag, jhanda: 🏁 🚩 🏳️ 🏴
        red flag: 🚩
        nepal, nepali: 🇳🇵 🏔️ 🙏
        india, bharat, hindi: 🇮🇳
        usa, us, america, american, states: 🇺🇸 🗽 🦅
        uk, britain, british: 🇬🇧
        england, english: 🏴󠁧󠁢󠁥󠁮󠁧󠁿 🇬🇧
        uae, dubai: 🇦🇪
        australia, aussie: 🇦🇺 🦘 🐨
        japan, japanese: 🇯🇵 🗾 🗼 🍣
        korea, korean: 🇰🇷
        china, chinese: 🇨🇳 🥡 🐉
        qatar, doha: 🇶🇦
        germany, german: 🇩🇪
        france, french, paris: 🇫🇷 🗼 🥐
        spain, spanish: 🇪🇸
        turkey: 🦃 🇹🇷
        tibet: 🏔️ 🪷
        europe, eu: 🇪🇺 🌍
        """
}
