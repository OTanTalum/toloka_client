import 'tmdb.dart';

/// Українські назви найчастіших ключових слів за номером у TMDB, від
/// найчастішого. Сам каталог має їх лише англійською.
const ukrainianKeywords = <int, String>{
  818: 'за книгою', // based on novel or book
  9663: 'продовження', // sequel
  9717: 'за коміксом', // based on comic
  9715: 'супергерої', // superhero
  2343: 'магія', // magic
  242: 'Нью-Йорк', // new york city
  6054: 'дружба', // friendship
  33637: 'надздібності', // super power
  210024: 'аніме', // anime
  180547: 'кіновсесвіт Marvel', // marvel cinematic universe (mcu)
  278823: '3D-анімація', // 3d animation
  9826: 'вбивство', // murder
  4565: 'антиутопія', // dystopia
  3289: 'лиходій', // villain
  18035: 'родина', // family
  6152: 'надприродне', // supernatural
  13141: 'за манґою', // based on manga
  9748: 'помста', // revenge
  11322: 'головна героїня', // female protagonist
  193171: 'ситком', // sitcom
  9882: 'космос', // space
  4379: 'подорожі в часі', // time travel
  779: 'бойові мистецтва', // martial arts
  246466: 'за підлітковим романом', // based on young adult novel
  703: 'детектив', // detective
  9672: 'засновано на реальних подіях', // based on true story
  10349: 'виживання', // survival
  207268: 'неонуар', // neo-noir
  9840: 'романтика', // romance
  9951: 'прибульці', // alien
  1701: 'герой', // hero
  207826: 'сьонен', // shounen
  10123: 'чорна комедія', // dark comedy
  15285: 'спін-оф', // spin off
  616: 'відьма', // witch
  12565: 'психологічний трилер', // psychological thriller
  10683: 'дорослішання', // coming of age
  314730: 'напружене', // suspenseful
  321464: 'інтенсивне', // intense
  322942: 'пригоди', // adventure
  6270: 'старша школа', // high school
  161176: 'космічна опера', // space opera
  380: 'брати й сестри', // sibling relationship
  12670: 'Лос-Анджелес', // los angeles, california
  281585: 'надихає', // inspirational
  207317: 'Різдво', // christmas
  10873: 'школа', // school
  10714: 'серійний убивця', // serial killer
  315058: 'жахи', // horror
  9673: 'кохання', // love
  6149: 'поліція', // police
  5340: 'розслідування', // investigation
  158718: 'ЛГБТ', // lgbt
  10235: 'родинні стосунки', // family relationships
  309974: 'абсурд', // absurd
  293198: 'фентезі', // fantasy
  310: 'штучний інтелект', // artificial intelligence (a.i.)
  14643: 'битва', // battle
  1415: 'маленьке місто', // small town
  65: 'свято', // holiday
  10614: 'трагедія', // tragedy
  170362: 'фентезійний світ', // fantasy world
  212737: 'філософське', // philosophical
  3801: 'космічні подорожі', // space travel
  269233: 'добро проти зла', // good versus evil
  177895: 'темне фентезі', // dark fantasy
  4458: 'постапокаліпсис', // post-apocalyptic future
  9714: 'ремейк', // remake
  208289: '1980-ті', // 1980s
  1308: 'таємна особистість', // secret identity
  155030: 'команда супергероїв', // superhero team
  177912: 'чарівник', // wizard
  389622: 'Pixar', // pixar
  1299: 'чудовисько', // monster
  15060: 'костюмована драма', // period drama
  697: 'втрата близької людини', // loss of loved one
  212: 'Лондон', // london, england
  1612: 'космічний корабель', // spacecraft
  162846: 'привид', // ghost
  11162: 'мінісеріал', // miniseries
  162365: 'військові', // military
  7002: 'месник', // vigilante
  1721: 'бійка', // fight
  12995: 'історичне', // historical fiction
  8201: 'сатира', // satire
  273967: 'війна', // war
  2095: 'антигерой', // anti hero
  15001: 'демон', // demon
  3335: 'Геловін', // halloween
  9713: 'друзі', // friends
  10292: 'криваві сцени', // gore
  268067: 'поліцейський детектив', // police procedural
  14544: 'роботи', // robot
  9675: 'приквел', // prequel
  316362: 'трилер', // thriller
  207372: 'мандрівка заради мети', // quest
  10041: 'проблемна родина', // dysfunctional family
  3149: 'гангстери', // gangster
  10291: 'організована злочинність', // organized crime
  10051: 'пограбування', // heist
  2964: 'майбутнє', // future
  6513: 'мультфільм', // cartoon
  3741: 'ток-шоу', // talk show
  11477: 'тварини як люди', // anthropomorphism
  208992: '1960-ті', // 1960s
  296608: 'підлітки', // teenager
  83: 'порятунок світу', // saving the world
  10085: 'зрада', // betrayal
  1812: 'ФБР', // fbi
  187056: 'режисерка', // woman director
  10410: 'змова', // conspiracy
  41645: 'за відеогрою', // based on video game
  193400: 'підліткова драма', // teen drama
  970: 'батьки й діти', // parent child relationship
  1228: '1970-ті', // 1970s
  417: 'корупція', // corruption
  6733: 'цькування', // bullying
  161919: 'анімація для дорослих', // adult animation
  163074: 'суперлиходій', // super villain
  194404: 'суперлиходій', // supervillain
  207883: '1940-ві', // 1940s
  295907: 'психологічні жахи', // psychological horror
  2041: 'острів', // island
  13031: 'істота', // creature
  14955: 'бійка', // fighting
  256183: 'надприродні жахи', // supernatural horror
  6078: 'політика', // politics
  240119: 'батько й син', // father son relationship
  240315: 'мати й донька', // mother daughter relationship
  240303: 'батько й донька', // father daughter relationship
  3271: 'таємна організація', // secret organization
  161982: 'розслідування вбивства', // murder investigation
  803: 'андроїди', // android
  312898: 'насильство', // violence
  1930: 'викрадення', // kidnapping
  10794: 'сніг', // snow
  6259: 'психопат', // psychopath
  387: 'Каліфорнія', // california
  5565: 'біографія', // biography
  14760: 'науковці', // scientist
  336530: 'підліткове фентезі', // teen fantasy
  4344: 'мюзикл', // musical
  15162: 'собака', // dog
  199262: 'теленовела', // telenovela
  207928: 'XIX століття', // 19th century
  309029: 'психологічна драма', // psychological drama
  3737: 'смерть і вмирання', // dying and death
  378: "в'язниця", // prison
  12570: 'хто вбивця', // whodunit
  1523: 'одержимість', // obsession
  208349: 'діти', // kids
  6092: 'армія', // army
  3205: 'казка', // fairy tale
  392: 'Англія', // england
  10909: 'адвокати', // lawyer
  9823: 'суперництво', // rivalry
  1956: 'Друга світова війна', // world war ii
  12554: 'дракони', // dragon
  9935: 'подорож', // travel
  13014: 'сироти', // orphan
  165317: 'за фільмом', // based on movie
  242216: 'вечірнє шоу', // late-night show
  189402: 'розслідування злочину', // crime investigation
  157241: 'розслідування злочину', // criminal investigation
  9957: 'самотність', // loneliness
  4776: 'перегони з часом', // race against time
  1566: 'сни', // dreams
  4613: 'навчання', // training
  2887: 'маніпуляції', // manipulation
  9856: 'спогади', // flashback
  801: 'мисливець за головами', // bounty hunter
  211227: 'високе фентезі', // high fantasy
  9887: 'сюрреалізм', // surrealism
  128: 'любовний трикутник', // love triangle
  10685: 'втеча', // escape
  11687: 'звертання до глядача', // breaking the fourth wall
  34079: 'смерть', // death
  1157: 'чоловік і дружина', // husband wife relationship
  7464: 'алкоголізм', // alcoholism
  10541: 'прокляття', // curse
  9755: 'пародія', // parody
  271: 'змагання', // competition
  1852: 'мутанти', // mutant
  3133: 'вампіри', // vampire
  1326: 'подружня зрада', // infidelity
  180734: 'супергерой у масці', // masked superhero
  207046: 'загадкове вбивство', // murder mystery
  155294: 'родинний конфлікт', // family conflict
  9706: 'антологія', // anthology
  175428: 'шукач пригод', // adventurer
  18543: 'бій', // combat
  603: 'ельфи', // elves
  3930: 'хоробрість', // bravery
  234213: 'меч і магія', // sword and sorcery
  90: 'Париж', // paris, france
  9799: 'романтична комедія', // romcom
  11612: 'лікарня', // hospital
  13005: 'лікарі', // doctor
  15009: 'злочинці', // criminal
  12564: 'перевертні', // werewolf
  12380: 'турнір', // tournament
  322268: 'комедія', // comedy
  14964: 'наркотики', // drugs
  161184: 'перезапуск', // reboot
  12332: 'апокаліпсис', // apocalypse
  14909: 'вторгнення прибульців', // alien invasion
  470: 'шпигуни', // spy
  272553: 'психологічне', // psychological
  15126: 'історичне', // historical
  11107: 'рятувальна місія', // rescue mission
  4232: 'меланхолія', // melancholy
  225012: 'сатира', // satirical
  4238: 'обранець', // chosen one
  12190: 'кіберпанк', // cyberpunk
  780: 'кунг-фу', // kung fu
  209220: 'актори й анімація', // live action and animation
  41329: 'психічні розлади', // mental illness
  243230: 'паралельний світ', // parallel universe
  11436: 'спокута', // redemption
  192772: 'історична драма', // historical drama
  530: 'пророцтво', // prophecy
  3884: 'школа магії', // school of witchcraft
  4289: 'таємний агент', // secret agent
  7376: 'принцеса', // princess
  582: 'Сан-Франциско', // san francisco, california
  295809: 'таємниця', // secret
  175629: 'альтернативна реальність', // alternative reality
  242214: 'історія походження', // origin story
  188957: 'вірус', // virus
  213104: 'супергерой-підліток', // teen superhero
  520: 'Чикаго', // chicago, illinois
  10158: 'чужа планета', // alien planet
  10761: 'надлюди', // superhuman
  18249: 'гра', // game
  11514: 'соціальна сатира', // social satire
  11196: 'повстання', // rebellion
  18034: 'пустеля', // desert
  894: 'депресія', // depression
  180523: 'сусіди', // neighborhood
  679: 'кіборги', // cyborg
  10950: 'перестрілка', // shootout
  3799: 'корабель', // ship
  12988: 'пірати', // pirate
  233: 'Японія', // japan
  9725: 'бій на мечах', // sword fight
  931: 'ревнощі', // jealousy
  1453: 'амнезія', // amnesia
};

/// Сцени після титрів: службова позначка, а не тема фільму.
const _service = {179430, 179431};

/// Враження глядачів на зразок «amused» чи «admiring» нічого не кажуть про
/// фільм. Більшість стоїть у каталозі одним проміжком номерів.
bool _isMood(int id) => id >= 325761 && id <= 325860 || _moods.contains(id);

const _moods = {
  164246, // nostalgic
  197582, // mysterious
  202371, // aggressive
  209673, // calm
  210434, // thoughtful
  211659, // somber
  239797, // complex
  240422, // wonder
  251667, // anxious
  259094, // dark
  259376, // playful
  261264, // dreary
  266753, // cautionary
  269808, // introspective
  288816, // lighthearted
  292593, // intimate
  303310, // joyous
  311315, // dramatic
  316832, // tense
  319319, // sentimental
  319397, // witty
  320420, // hilarious
  323809, // depressing
  324429, // romantic
  324713, // whimsical
};

/// Слово не описує сам фільм, тож показувати й порівнювати його не варто.
bool isServiceKeyword(int id) => _service.contains(id) || _isMood(id);

/// Слова, які варто показати: спершу перекладені, далі англійські.
List<TmdbTag> readableKeywords(List<TmdbTag> keywords) {
  final seen = <String>{};
  final translated = <TmdbTag>[];
  final english = <TmdbTag>[];
  for (final (:id, :name) in keywords) {
    if (isServiceKeyword(id)) continue;
    final ukrainian = ukrainianKeywords[id];
    // Кілька англійських слів можуть мати один переклад.
    if (!seen.add(ukrainian ?? name)) continue;
    ukrainian == null
        ? english.add((id: id, name: name))
        : translated.add((id: id, name: ukrainian));
  }
  return [...translated, ...english];
}
