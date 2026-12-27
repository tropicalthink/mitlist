import 'item_glyph.dart' show ItemGlyph;
import 'item_pictures.dart';

// The words behind the item pictures. Written folded (lower case, accents
// dropped: foldItemWords), separated by |; test/utils/item_glyph_test.dart
// checks they are. English (also the catalog's slugs), German, Dutch,
// French, Spanish. A browser has them as a file: after a change run
// `dart run tool/gen_web_words.dart`.

const kItemPictures = ItemPictures(_glyphWords, romance: _romance);

/// Known words only French or Spanish use: a name with one of them names
/// the thing first ("Melon miel", "Yaourt fraise").
const _romance = <String>{
  'abadejo',
  'abats',
  'abricot',
  'abricots',
  'abrillantador',
  'absenta',
  'acedera',
  'aceite',
  'aceites',
  'aceituna',
  'aceitunas',
  'achicoria',
  'achillee',
  'aciano',
  'acondicionador',
  'acuario',
  'acuarios',
  'adelfa',
  'aderezo',
  'advocaat',
  'advokaat',
  'agneau',
  'agua',
  'aguacates',
  'aguardiente',
  'aguas',
  'aguilena',
  'aiglefin',
  'ail',
  'ailes',
  'airelle',
  'airelles',
  'ajo',
  'ajos',
  'albahaca',
  'albaricoque',
  'albaricoques',
  'albondiga',
  'albondigas',
  'alcachofa',
  'alcachofas',
  'alcaparras',
  'alcaravea',
  'algodon',
  'alitas',
  'almeja',
  'almendra',
  'almendras',
  'alubias',
  'amande',
  'amandes',
  'amapola',
  'amapolas',
  'amaranto',
  'ambientador',
  'ammoniaque',
  'amoniaco',
  'ampoule',
  'anacardos',
  'anchoas',
  'anchois',
  'ancolie',
  'anemona',
  'aneth',
  'anguila',
  'anguille',
  'apio',
  'aquariums',
  'arachide',
  'arandano',
  'arandanos',
  'arenque',
  'arenques',
  'argousier',
  'arome',
  'arroz',
  'artichaut',
  'artichauts',
  'arvejas',
  'asado',
  'asperge',
  'asperges',
  'asperule',
  'aspiradora',
  'aspirateur',
  'aspirine',
  'assouplissant',
  'atun',
  'aubepine',
  'aubergines',
  'ave',
  'avellana',
  'avellanas',
  'avena',
  'aves',
  'avocat',
  'avocats',
  'azafran',
  'azucar',
  'azucena',
  'azuki',
  'babero',
  'baberos',
  'babeurre',
  'bacalao',
  'balai',
  'bambou',
  'bambu',
  'bande',
  'bandeau',
  'bandes',
  'barra',
  'basilic',
  'batata',
  'batatas',
  'batida',
  'batido',
  'bavette',
  'bavoir',
  'bavoirs',
  'bebe',
  'bebes',
  'beicon',
  'beignet',
  'beignets',
  'berenjena',
  'berenjenas',
  'berros',
  'besugo',
  'betterave',
  'betteraves',
  'beurre',
  'biberon',
  'biberones',
  'biberons',
  'bicarbonate',
  'bicarbonato',
  'biere',
  'bieres',
  'bigoudis',
  'biotina',
  'biotine',
  'bizcocho',
  'blanche',
  'ble',
  'bleuet',
  'bocadillo',
  'boeuf',
  'bogavante',
  'bollo',
  'bollos',
  'bolsa',
  'bolsas',
  'bolsitas',
  'bombilla',
  'bonetero',
  'boniato',
  'boniatos',
  'borraja',
  'bougainvillee',
  'bougies',
  'bouilloire',
  'boulette',
  'boulettes',
  'bourrache',
  'brebis',
  'bretzel',
  'bretzels',
  'brocha',
  'brochet',
  'brocoli',
  'brocolis',
  'bromelia',
  'brote',
  'brotes',
  'buganvilla',
  'caballa',
  'cabillaud',
  'cacahuete',
  'cacahuetes',
  'cacao',
  'cafes',
  'cafetiere',
  'caille',
  'calabacin',
  'calamar',
  'calamars',
  'calamo',
  'calcetines',
  'calcio',
  'caldo',
  'callos',
  'camaron',
  'camarones',
  'cambiador',
  'camelia',
  'camelias',
  'camomille',
  'camote',
  'campanula',
  'campanule',
  'canard',
  'canela',
  'cangrejo',
  'canneberge',
  'cannelle',
  'canonigos',
  'caoutchouc',
  'capres',
  'capsulas',
  'capuchina',
  'capuchino',
  'capucine',
  'caramelo',
  'caramelos',
  'caramels',
  'carbonero',
  'carotte',
  'carottes',
  'carpa',
  'carpe',
  'carvi',
  'cassis',
  'castana',
  'castanas',
  'caza',
  'cazuela',
  'cebada',
  'cebolla',
  'cebollas',
  'cebollino',
  'celeri',
  'cepes',
  'cerdo',
  'cereales',
  'cereza',
  'cerezas',
  'cerf',
  'cerfeuil',
  'cerise',
  'cerises',
  'cerveza',
  'cervezas',
  'chalota',
  'chalotas',
  'champan',
  'champignons',
  'champinon',
  'champinones',
  'champu',
  'chapelure',
  'charcuterie',
  'chat',
  'chataigne',
  'chataignes',
  'chats',
  'chaussettes',
  'chevre',
  'chicharrones',
  'chicle',
  'chien',
  'chiens',
  'chiffon',
  'chiffons',
  'chile',
  'chiles',
  'chipotles',
  'chirivia',
  'chirivias',
  'chocolat',
  'chocolats',
  'chou',
  'choucroute',
  'choux',
  'chuches',
  'chucrut',
  'chuleta',
  'chuletas',
  'chupete',
  'ciboulette',
  'ciclamen',
  'ciervo',
  'ciruela',
  'ciruelas',
  'citron',
  'citronnelle',
  'citrons',
  'clara',
  'clavel',
  'clavo',
  'cobaya',
  'cobayas',
  'cochecito',
  'cochon',
  'cocos',
  'codillo',
  'codorniz',
  'colageno',
  'colas',
  'coliflor',
  'colinabo',
  'collagene',
  'collant',
  'colorete',
  'comedero',
  'comida',
  'comino',
  'compota',
  'compotes',
  'comprime',
  'comprimes',
  'comprimidos',
  'conac',
  'concombre',
  'condimento',
  'conejo',
  'confiture',
  'confitures',
  'congre',
  'congrio',
  'conserva',
  'conservas',
  'conserve',
  'conserves',
  'coquelicot',
  'cordero',
  'coriandre',
  'cornichons',
  'correa',
  'corrector',
  'cortaunas',
  'costillas',
  'cotelette',
  'cotelettes',
  'coton',
  'couche',
  'couches',
  'courgette',
  'courgettes',
  'crabe',
  'crayons',
  'creatina',
  'crema',
  'cremant',
  'creme',
  'cresson',
  'crevette',
  'crevettes',
  'crisantemo',
  'croquetas',
  'cruasan',
  'curcuma',
  'deboucheur',
  'degraissant',
  'delineador',
  'demaquillant',
  'dentifrice',
  'desengrasante',
  'desinfectant',
  'desinfectante',
  'desmaquillante',
  'desodorante',
  'desodorisant',
  'detachant',
  'detartrant',
  'detergente',
  'diadema',
  'digitale',
  'dinde',
  'dissolvant',
  'dona',
  'dorada',
  'dorado',
  'durazno',
  'eau',
  'eaux',
  'echalote',
  'echalotes',
  'echinacee',
  'echine',
  'edulcorant',
  'edulcorante',
  'eglantier',
  'eglefino',
  'elote',
  'embutido',
  'embutidos',
  'empanada',
  'enchiladas',
  'eneldo',
  'enlatado',
  'enlatados',
  'ensalada',
  'epeautre',
  'epice',
  'epices',
  'epinard',
  'epinards',
  'eponge',
  'eponges',
  'equinacea',
  'escabiosa',
  'escalope',
  'escaramujo',
  'escoba',
  'esmalte',
  'espadon',
  'espagueti',
  'espaguetis',
  'esparrago',
  'esparragos',
  'especia',
  'especias',
  'espelta',
  'espinaca',
  'espinacas',
  'esponja',
  'esponjas',
  'espumoso',
  'estrella',
  'estropajo',
  'eucalipto',
  'falafels',
  'farine',
  'fecule',
  'fenouil',
  'feves',
  'fideo',
  'fideos',
  'fil',
  'filet',
  'filete',
  'filetes',
  'filets',
  'fino',
  'flet',
  'fletan',
  'fleur',
  'fleurs',
  'flor',
  'flores',
  'foie',
  'foin',
  'fond',
  'fondues',
  'fougere',
  'fraise',
  'fraises',
  'framboise',
  'framboises',
  'frambuesa',
  'frambuesas',
  'frasco',
  'fregona',
  'fresa',
  'fresas',
  'fresia',
  'friandises',
  'frijoles',
  'frites',
  'fromage',
  'fucsia',
  'fusain',
  'gachas',
  'galleta',
  'galletas',
  'gallineta',
  'gambas',
  'gamelle',
  'gamuza',
  'ganso',
  'gants',
  'garbanzo',
  'garbanzos',
  'gaseosa',
  'gateau',
  'gateaux',
  'gato',
  'gatos',
  'gaufre',
  'gaufres',
  'gelules',
  'genciana',
  'gentiane',
  'geranio',
  'geranium',
  'germe',
  'gigot',
  'gigoteuse',
  'gingembre',
  'girasol',
  'girolles',
  'glace',
  'glacons',
  'gladiolo',
  'glaieul',
  'glas',
  'glicinia',
  'glycine',
  'gofre',
  'gofres',
  'gominolas',
  'gordolobo',
  'goulasch',
  'graine',
  'graines',
  'griffoir',
  'griotte',
  'griottes',
  'groseille',
  'groseilles',
  'grosella',
  'grosellas',
  'guantes',
  'guimauves',
  'guinda',
  'guindas',
  'guindilla',
  'guindillas',
  'guisante',
  'guisantes',
  'gulash',
  'habas',
  'hamamelis',
  'hamburguesa',
  'hamsters',
  'hareng',
  'harengs',
  'haricots',
  'harina',
  'helado',
  'helecho',
  'heno',
  'herbes',
  'hervidor',
  'hiedra',
  'hielo',
  'hierbabuena',
  'hierbas',
  'hierro',
  'higado',
  'hinojo',
  'hiperico',
  'hochet',
  'hojaldre',
  'homard',
  'horquillas',
  'hortensia',
  'hortensias',
  'houmous',
  'hueso',
  'huesos',
  'huevas',
  'huevo',
  'huevos',
  'huile',
  'huiles',
  'huitre',
  'huitres',
  'immortelle',
  'iode',
  'iris',
  'jabali',
  'jabon',
  'jacinthe',
  'jacinto',
  'jalea',
  'jaleas',
  'jambon',
  'jamon',
  'jarabe',
  'jaula',
  'javel',
  'jazmin',
  'jengibre',
  'jerez',
  'jonquille',
  'jouet',
  'jouets',
  'judias',
  'jugo',
  'jugos',
  'juguete',
  'juguetes',
  'jus',
  'knodel',
  'knoedel',
  'labial',
  'laca',
  'laisse',
  'lait',
  'laitue',
  'langosta',
  'langostinos',
  'langouste',
  'langue',
  'lapin',
  'laque',
  'lasana',
  'lata',
  'latas',
  'laurel',
  'laurier',
  'lavadora',
  'lavanda',
  'lavande',
  'lavavajillas',
  'leche',
  'lechuga',
  'lecithine',
  'legumes',
  'lejia',
  'lengua',
  'lenguado',
  'lenteja',
  'lentejas',
  'lentille',
  'lentilles',
  'lessive',
  'lessives',
  'levadura',
  'levain',
  'levure',
  'licor',
  'lierre',
  'lieu',
  'lilas',
  'limande',
  'limas',
  'limon',
  'limonada',
  'limonadas',
  'limones',
  'limpiacristales',
  'limpiador',
  'lingettes',
  'lingue',
  'lirio',
  'lis',
  'litiere',
  'liveche',
  'lomo',
  'lotte',
  'loup',
  'lubina',
  'lucio',
  'lucioperca',
  'lupino',
  'lys',
  'macaron',
  'macarrones',
  'maceta',
  'mache',
  'magdalenas',
  'magnesio',
  'magret',
  'maiz',
  'mandarina',
  'mangue',
  'mangues',
  'manoplas',
  'mantequilla',
  'manzana',
  'manzanas',
  'manzanilla',
  'maquereau',
  'maquillage',
  'maquillaje',
  'margarina',
  'margarita',
  'marjolaine',
  'marron',
  'mascotas',
  'mayonesa',
  'mazapan',
  'mazorca',
  'mazorcas',
  'medias',
  'medicamentos',
  'medicaments',
  'mejillon',
  'mejillones',
  'mejorana',
  'melange',
  'melasse',
  'melatonina',
  'melatonine',
  'melaza',
  'melisa',
  'melisse',
  'melocoton',
  'melocotones',
  'membrillo',
  'menta',
  'menthe',
  'merengue',
  'merlan',
  'merlu',
  'merluza',
  'mermelada',
  'mermeladas',
  'mezcla',
  'miel',
  'mijo',
  'milenrama',
  'millepertuis',
  'molene',
  'monarde',
  'mora',
  'moras',
  'mordedor',
  'mortadela',
  'morue',
  'mostaza',
  'moufles',
  'moule',
  'moules',
  'mousse',
  'mousseux',
  'moutarde',
  'muguet',
  'multiusos',
  'multivitamine',
  'mure',
  'mures',
  'muscade',
  'myosotis',
  'myrtille',
  'myrtilles',
  'nabo',
  'nabos',
  'naranja',
  'naranjas',
  'narcis',
  'narciso',
  'nata',
  'natillas',
  'navet',
  'navets',
  'nectarina',
  'nenufar',
  'nenuphar',
  'nettoyant',
  'nettoyants',
  'nigelle',
  'niveole',
  'noisette',
  'noisettes',
  'noix',
  'nomeolvides',
  'nouille',
  'nouilles',
  'nourriture',
  'nueces',
  'oeillet',
  'oeuf',
  'oeufs',
  'oie',
  'oignon',
  'oignons',
  'oiseau',
  'oiseaux',
  'oliva',
  'olivas',
  'oporto',
  'orge',
  'orquidea',
  'ortie',
  'ortiga',
  'orujo',
  'oseille',
  'ostras',
  'oursons',
  'pain',
  'pajaros',
  'palmier',
  'palomitas',
  'pamplemousse',
  'pan',
  'panais',
  'panal',
  'panales',
  'panceta',
  'panecillo',
  'panecillos',
  'panqueque',
  'panqueques',
  'pansements',
  'papa',
  'papas',
  'papilla',
  'pasas',
  'passiflore',
  'pastel',
  'pasteles',
  'pasteque',
  'pasteques',
  'pastilla',
  'pastillas',
  'patata',
  'patatas',
  'pate',
  'pates',
  'pato',
  'pavo',
  'pecan',
  'peche',
  'peches',
  'peigne',
  'peignes',
  'peine',
  'peines',
  'pens',
  'pensamiento',
  'pensee',
  'peonia',
  'pepinillos',
  'pepino',
  'pera',
  'peras',
  'perca',
  'perche',
  'perejil',
  'perifollo',
  'perro',
  'perros',
  'perruche',
  'persil',
  'pescado',
  'pescados',
  'petillant',
  'pez',
  'pienso',
  'pies',
  'pignons',
  'pil',
  'pilas',
  'piles',
  'piment',
  'pimenton',
  'piments',
  'pimienta',
  'pimiento',
  'pimientos',
  'pina',
  'pinas',
  'pinceau',
  'pinones',
  'pissenlit',
  'pistaches',
  'pistachos',
  'pivoine',
  'planta',
  'plantas',
  'plante',
  'plantes',
  'platano',
  'platanos',
  'platija',
  'plie',
  'poire',
  'poireau',
  'poireaux',
  'poires',
  'pois',
  'poisson',
  'poissons',
  'poivre',
  'poivron',
  'poivrons',
  'pollo',
  'polvo',
  'polvos',
  'pomme',
  'pommes',
  'ponche',
  'porc',
  'porto',
  'potasio',
  'potito',
  'poubelle',
  'poudre',
  'poudres',
  'poulet',
  'poulpe',
  'pourpier',
  'pousse',
  'pousses',
  'poussette',
  'primevere',
  'probiotiques',
  'prunes',
  'pudin',
  'puerco',
  'puerro',
  'puerros',
  'pulpo',
  'pulsatila',
  'queso',
  'quitaesmalte',
  'quitamanchas',
  'rabano',
  'radis',
  'ragu',
  'raifort',
  'ramo',
  'rape',
  'rascador',
  'rasoir',
  'ravioles',
  'raviolis',
  'recogedor',
  'refresco',
  'regaliz',
  'reglisse',
  'remolacha',
  'remolachas',
  'renouee',
  'repollo',
  'requeson',
  'res',
  'rhum',
  'rillettes',
  'rinones',
  'riz',
  'robalo',
  'rodaballo',
  'rododendro',
  'rognons',
  'romana',
  'romarin',
  'romero',
  'ron',
  'roquette',
  'rosado',
  'rosal',
  'rosas',
  'rosbif',
  'rosier',
  'rouge',
  'rouget',
  'ruban',
  'rucula',
  'rulos',
  'sac',
  'sachets',
  'sacs',
  'safran',
  'saindoux',
  'sal',
  'salade',
  'salchicha',
  'salchichas',
  'salchichon',
  'salmonete',
  'salsas',
  'salsifi',
  'salsifis',
  'salvado',
  'salvia',
  'sandia',
  'sandias',
  'sandre',
  'sanglier',
  'saponaire',
  'sardinas',
  'sarrasin',
  'saucisse',
  'saucisses',
  'saucisson',
  'sauge',
  'saumon',
  'savon',
  'scabieuse',
  'sebaste',
  'secadora',
  'sel',
  'selenio',
  'semillas',
  'semola',
  'semoule',
  'serbal',
  'serpilliere',
  'serviette',
  'serviettes',
  'servilletas',
  'setas',
  'shake',
  'shampooing',
  'sidra',
  'siempreviva',
  'sirop',
  'sirope',
  'solomillo',
  'son',
  'sonajero',
  'sopa',
  'sopas',
  'sorbier',
  'souci',
  'soupe',
  'soupes',
  'spaghettis',
  'suavizante',
  'sucette',
  'sucre',
  'tablette',
  'tablettes',
  'talco',
  'tallarines',
  'tamal',
  'tamarin',
  'tamarindo',
  'tarta',
  'tarte',
  'tas',
  'taza',
  'tendedero',
  'termometro',
  'ternera',
  'terre',
  'tetera',
  'theiere',
  'thermometre',
  'thon',
  'thym',
  'tinto',
  'tiritas',
  'tisane',
  'tisanes',
  'toallitas',
  'tocino',
  'tomates',
  'tomillo',
  'tonica',
  'topinambour',
  'torchon',
  'tortitas',
  'tostada',
  'tostadas',
  'totopos',
  'tournesol',
  'tournesols',
  'transat',
  'transportin',
  'trapo',
  'travers',
  'trenza',
  'tresse',
  'trigo',
  'tripes',
  'trona',
  'trucha',
  'trufa',
  'trufas',
  'truffe',
  'truffes',
  'truite',
  'tuetano',
  'tulipan',
  'tulipanes',
  'tulipe',
  'tulipes',
  'tupinambo',
  'ulmaria',
  'untable',
  'uva',
  'uvas',
  'vaca',
  'vainilla',
  'valeriana',
  'valeriane',
  'veau',
  'velas',
  'verdolaga',
  'verduras',
  'vermicelles',
  'vernis',
  'veronica',
  'veronique',
  'verveine',
  'viande',
  'vieira',
  'viennoiserie',
  'vin',
  'vinagre',
  'vinagres',
  'vinaigre',
  'vinaigres',
  'vinaigrette',
  'vino',
  'vinos',
  'vins',
  'violeta',
  'violets',
  'violette',
  'vitaminas',
  'vitamines',
  'volaille',
  'yaourt',
  'yema',
  'yodo',
  'yogur',
  'zanahoria',
  'zanahorias',
  'zumo',
  'zumos',
};

const _glyphWords = <PictureWords>[
  PictureWords(
    ItemGlyph('🥛', 'dairy'),
    'milk|milch|melk|lait|leche|latte intero|whole milk|vollmilch|'
    'volle melk|lait entier|leche entera|skimmed milk|semi skimmed milk|'
    'magermilch|halfvolle melk|lait demi ecreme|leche semidesnatada|'
    'lactose free milk|laktosefreie milch|condensed milk|kondensmilch|'
    'evaporated milk|lait concentre|leche condensada|leche evaporada|'
    'chocolate milk|schokomilch|kakaomilch|chocomelk|lait chocolate|'
    'leche con chocolate|batido|milkshake|milchshake|lassi|ayran|whey|'
    'molke|wei|lactoserum|suero de leche|milk powder|milchpulver|'
    'melkpoeder|lait en poudre|leche en polvo|oat milk|hafermilch|'
    'havermelk|lait d avoine|leche de avena|almond milk|mandelmilch|'
    'amandelmelk|lait d amande|leche de almendras|soy milk|sojamilch|'
    'sojamelk|lait de soja|leche de soja|rice milk|reismilch|oat drink|'
    'haferdrink|sojadrink|mandeldrink|reisdrink|kokosdrink|haverdrank|'
    'sojadrank|amandeldrank|rijstdrank|kokosdrank|boisson vegetale|'
    'bebida de avena|bebida de soja|bebida de almendras|bebida de arroz|'
    'bebida vegetal|cream|sahne|schlagsahne|kochsahne|saure sahne|'
    'sauerrahm|schmand|rahm|room|slagroom|kookroom|zure room|creme|'
    'creme fraiche|creme fraiche epaisse|creme liquide|creme fleurette|'
    'creme epaisse|nata|nata para montar|nata para cocinar|crema|'
    'crema agria|sour cream|whipping cream|double cream|single cream|'
    'heavy cream|half and half|smetana|coffee creamer|kaffeesahne|'
    'koffiemelk|kaffeeweisser|milk shake|pflanzencreme|'
    'pflanzenfettcreme|pflanzenmilch|pflanzendrink',
  ),
  PictureWords(
    ItemGlyph('🥛', 'dairy'),
    'kefir|buttermilk|buttermilch|karnemelk|babeurre|'
    'suero de mantequilla|eggnog',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🧀', 'dairy'),
    'cheese|kase|kaas|fromage|queso|formaggio|cheddar|gouda|edam|'
    'edammer|mozzarella|burrata|parmesan|parmigiano|grana padano|'
    'pecorino|feta|brie|camembert|emmental|emmentaler|gruyere|comte|'
    'appenzeller|tilsiter|tilsit|esrom|maasdam|maasdammer|leerdammer|'
    'vacherin|roquefort|gorgonzola|raclette|manchego|reblochon|munster|'
    'limburger|harzer|provolone|taleggio|fontina|asiago|scamorza|'
    'stracciatella|halloumi|paneer|mascarpone|ricotta|cottage cheese|'
    'huttenkase|cream cheese|frischkase|roomkaas|fromage frais|'
    'queso crema|queso fresco|bergkase|gratin cheese|reibekase|'
    'geriebener kase|fromage rape|queso rallado|cheese slices|'
    'kasescheiben|plakken kaas|saint albray|brebis|chevre|goat cheese|'
    'ziegenkase|geitenkaas|queso de cabra|blue cheese|blauschimmelkase|'
    'babybel|boursin|philadelphia|old amsterdam|belegen kaas|jonge kaas|'
    'oude kaas|cream cheese spread|frischkase aufstrich|streichkase|'
    'fromage a tartiner|queso de untar|queso untable|smeerkaas|'
    'smeerkaasje|morbier|edamer|maasdamer|weisslacker|kasewurfel|'
    'kasebruch',
  ),
  PictureWords(
    ItemGlyph('🥚', 'dairy'),
    'egg|eggs|ei|eier|eieren|oeuf|oeufs|huevo|huevos|egg yolk|eigelb|'
    'eidotter|eierdooier|jaune d oeuf|yema|egg white|eiweiss|eiwit|'
    'blanc d oeuf|clara de huevo|quail eggs|wachteleier|kwarteleitjes|'
    'oeufs de caille|huevos de codorniz|free range eggs|freilandeier|'
    'scharreleieren|boiled egg|gekochtes ei|soft boiled egg|'
    'hard boiled egg|easter eggs|ostereier|paaseieren|yolk|yolks|dotter|'
    'wachtelei|gansei|entenei|straussenei|fruhstucksei|ganseei',
  ),
  PictureWords(
    ItemGlyph('🍳', 'dairy'),
    'omelette|omelet|omlet|tortilla de patata|tortilla de patatas|'
    'tortilla espanola|tortilla de huevo|tortilla de huevos|'
    'scrambled eggs|ruhrei|roerei|oeufs brouilles|huevos revueltos|'
    'fried egg|spiegelei|oeuf au plat|huevo frito|omelett|eieromelett|'
    'eierspeise',
  ),
  PictureWords(
    ItemGlyph('🧈', 'dairy'),
    'butter|boter|beurre|mantequilla|margarine|margarina|ghee|'
    'butterschmalz|halvarine|roomboter|beurre doux|beurre sale|'
    'spreadable butter|streichzart|bratbutter|plant butter|'
    'pflanzenbutter|butter spread|vegan butter|plant based butter|'
    'beurre vegetal|mantequilla vegetal|margarine vegetale|'
    'beurre tartinable|mantequilla para untar',
  ),
  PictureWords(
    ItemGlyph('🥣', 'dairy'),
    'yogurt|yoghurt|joghurt|jogurt|yaourt|yogur|skyr|quark|kwark|'
    'magerquark|speisequark|fromage blanc|petit suisse|requeson|'
    'griechischer joghurt|greek yogurt|griekse yoghurt|yaourt grec|'
    'yogur griego|naturjoghurt|hangop|vla yoghurt',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍮', 'dairy'),
    'pudding|vla|custard|flan|creme brulee|creme caramel|panna cotta|'
    'natillas|creme dessert|griesspudding|rice pudding|milchreis|'
    'riz au lait|arroz con leche|rijstepap|rijstpap|puddingpulver|'
    'pudding powder|custard powder|vanillepudding|schokopudding|'
    'chocolate pudding|mousse au chocolat|chocolate mousse|tiramisu|'
    'pudin|pudines',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍨', 'frozen'),
    'ice cream|icecream|eiscreme|speiseeis|eis|ijs|roomijs|glace|'
    'creme glacee|helado|gelato|sorbet|sorbete|frozen yogurt|'
    'frozen yoghurt|vanilleeis|eiskrem|ice lolly|ice lollies|wassereis|'
    'ijsje|esquimau|polo|magnum',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍦', 'frozen'),
    'soft ice|softeis|ice cream cone|ice cream cones|eistute|eistuten|'
    'cornet de glace|cucurucho|cornetto',
  ),
  PictureWords(
    ItemGlyph('🍞', 'bakery'),
    'bread|brot|brood|pain|pan|toast|toastbrot|sandwich bread|'
    'vollkornbrot|roggenbrot|mischbrot|weissbrot|weizenbrot|graubrot|'
    'dinkelbrot|sauerteigbrot|sourdough|sourdough bread|bauernbrot|'
    'kastenbrot|krustenbrot|landbrot|pumpernickel|knackebrot|crispbread|'
    'zwieback|beschuit|biscotte|biscottes|pan de molde|pan integral|'
    'pain de mie|pain complet|volkoren brood|witbrood|bruinbrood|'
    'casino brood|brioche|focaccia|stollen|christstollen|panettone|'
    'white bread|whole wheat bread|wholemeal bread|rye bread|'
    'multigrain bread|toastbrood|sliced bread|pan tostado|tostadas|'
    'brotchen aufback|aufbackbrotchen|tresse|zopf|hefezopf|vlecht|'
    'trenza|challah|brioche tressee|braid|yeast braid|striezel|'
    'mohnstriezel|kornspitz',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🥖', 'bakery'),
    'baguette|baguettes|stokbrood|barra|barra de pan|ciabatta|'
    'stangenbrot|flute|ficelle|pain baguette|breadstick|breadsticks|'
    'grissini|pan de barra',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🥐', 'bakery'),
    'croissant|croissants|gipfeli|hornchen|kipferl|pastry|pastries|'
    'gebak|gebakjes|plunder|plundergeback|danish|danish pastry|'
    'viennoiserie|viennoiseries|pain au chocolat|pains au chocolat|'
    'chocolatine|napolitana|cruasan|cruasanes|puff pastry|blatterteig|'
    'bladerdeeg|pate feuilletee|hojaldre|croissant dough|franzbrotchen|'
    'schokocroissant|bollos|bolleria|quarktasche|kirschtasche|'
    'quarktaschen|schusterjunge',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🥯', 'bakery'),
    'bagel|bagels|roll|rolls|bun|buns|bread roll|bread rolls|'
    'dinner rolls|brotchen|semmel|semmeln|schrippe|schrippen|weckle|'
    'wecken|kaiser roll|kaisersemmel|laugenbrotchen|milchbrotchen|'
    'rosinenbrotchen|broodje|broodjes|bolletje|bolletjes|kaiserbroodje|'
    'petit pain|petits pains|panecillo|panecillos|bollo|hot dog buns|'
    'burger buns|hamburger buns|burgerbrotchen|brioche buns|'
    'hot cross bun|hot cross buns|streuselbrotchen|zeeuwse bolus|'
    'dampfnudel|dampfnudeln',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🫓', 'bakery'),
    'flatbread|fladenbrot|platbrood|pain plat|pan plano|wrap|wraps|'
    'tortilla|tortillas|tortilla wraps|flour tortillas|weizentortillas|'
    'pita|pitas|pita bread|pitabrot|pitabrood|pain pita|pan de pita|'
    'naan|naan bread|naanbrot|chapati|chapatis|lavash|yufka|'
    'turkish bread|quesadilla|quesadillas|piadina|arepa|arepas|langos|'
    'pita brot|roti bread|roti chapati',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🥨', 'bakery'),
    'pretzel|pretzels|brezel|brezeln|breze|brezn|laugenbrezel|'
    'butterbrezel|laugenstange|laugenstangen|laugengeback|krakeling|'
    'krakelingen|bretzel|bretzels|salzstangen|salzbrezeln|'
    'pretzel sticks|pretzel stick|lye stick|lye sticks|soletti',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🥞', 'bakery'),
    'pancake|pancakes|pfannkuchen|eierkuchen|palatschinken|pannenkoek|'
    'pannenkoeken|poffertjes|crepe|crepes|blini|blinis|tortitas|'
    'panqueque|panqueques|hotcakes|kaiserschmarrn|potato pancakes|'
    'kartoffelpuffer|reibekuchen|latkes',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🧇', 'bakery'),
    'waffle|waffles|waffel|waffeln|wafel|wafels|stroopwafel|'
    'stroopwafels|gaufre|gaufres|gaufrette|gofre|gofres|belgian waffles|'
    'lutticher waffeln',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍰', 'bakery'),
    'cake|cakes|kuchen|torte|torten|taart|taartje|gebakje|gateau|'
    'gateaux|tarta|tartas|pastel|pasteles|bizcocho|cheesecake|'
    'kasekuchen|kwarktaart|gateau au fromage|tarta de queso|'
    'marmorkuchen|ruhrkuchen|sachertorte|schwarzwalder kirschtorte|'
    'black forest cake|apfelkuchen|zwetschgenkuchen|streuselkuchen|'
    'bienenstich|baumkuchen|carrot cake|rueblitorte|lemon cake|'
    'pound cake|sponge cake|biskuit|cake mix|backmischung|bakmix|'
    'brownie|brownies|swiss roll|biskuitrolle|cake roll|muffin mix|'
    'cake pops|petit four|petits fours|stollen konfekt|lebkuchenherz|'
    'eclair|eclairs|profiteroles|windbeutel|bossche bol|tompouce|'
    'tompoes|amandelspijs|biskuitboden|kuchenboden|tortenboden|'
    'obstboden|eierschecke',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🎂', 'bakery'),
    'birthday cake|geburtstagstorte|geburtstagskuchen|verjaardagstaart|'
    'gateau d anniversaire|tarta de cumpleanos',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🧁', 'bakery'),
    'muffin|muffins|cupcake|cupcakes|magdalena|magdalenas|madeleine|'
    'madeleines|cakeje|cakejes|mini muffins',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🥧', 'bakery'),
    'pie|pies|quiche|quiches|tart|tarts|tarte|tartes|tartelette|'
    'tartelettes|tartaleta|tartaletas|strudel|apfelstrudel|apple pie|'
    'apfeltasche|apfeltaschen|empanada gallega|pastete|pasteten|pot pie|'
    'pork pie|meat pie|shepherd s pie|cottage pie|vlaai|appeltaart|'
    'flan patissier|clafoutis|tourte|galette des rois|tarte flambee|'
    'flammkuchen',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍩', 'bakery'),
    'donut|donuts|doughnut|doughnuts|krapfen|berliner|'
    'berliner pfannkuchen|kreppel|beignet|beignets|rosquilla|rosquillas|'
    'dona|donas|oliebol|oliebollen|churros|churro|sufganiyot|bomboloni',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍪', 'snacks'),
    'cookie|cookies|biscuit|biscuits|kekse|keks|platzchen|koekje|'
    'koekjes|koek|galleta|galletas|cracker|crackers|speculoos|'
    'spekulatius|speculaas|lebkuchen|gingerbread|gingerbread men|'
    'pain d epices|pan de jengibre|shortbread|butterkekse|'
    'butter cookies|macaron|macarons|macaroon|macaroons|makronen|'
    'kokosmakronen|amaretti|biscotti|cantuccini|wafers|waffelrollen|'
    'oreo|oreos|digestives|digestive biscuits|petit beurre|leibniz|'
    'prinzenrolle|bastogne|kletskoppen|evergreen|liga|sprits|stroopkoek|'
    'ontbijtkoek|peperkoek|tuc|ritz|salzgeback|cracottes|galletas maria|'
    'chocolate chip cookies|haferkekse|oatmeal cookies|bretzels sales|'
    'soda crackers|plaetzchen|mandelgeback|kasegeback|eierlikorgeback',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍏', 'produce'),
    'apple|apples|apfel|appel|appels|pomme|manzana|manzanas|'
    'granny smith|elstar|jonagold|braeburn|gala|pink lady|boskoop|'
    'golden delicious|fuji|cox|tafelappel|appelen|apfelmus apfel',
  ),
  PictureWords(
    ItemGlyph('🍐', 'produce'),
    'pear|pears|birne|birnen|peer|peren|poire|poires|pera|peras|nashi|'
    'nashi pear|asian pear|conference peren|williams birne|doyenne',
  ),
  PictureWords(
    ItemGlyph('🍊', 'produce'),
    'orange|oranges|orangen|apfelsine|apfelsinen|sinaasappel|'
    'sinaasappels|naranja|naranjas|blood orange|blutorange|'
    'bloedsinaasappel|orange sanguine|naranja sanguina|mandarin|'
    'mandarins|mandarine|mandarinen|mandarijn|mandarijnen|mandarina|'
    'mandarinas|clementine|clementines|clementinen|clementina|'
    'clementinas|tangerine|tangerines|satsuma|satsumas|grapefruit|'
    'grapefruits|pampelmuse|pamplemousse|pomelo|pomelos|kumquat|'
    'kumquats|minneola|navel orange|navelorange',
  ),
  PictureWords(
    ItemGlyph('🍋', 'produce'),
    'lemon|lemons|zitrone|zitronen|citroen|citroenen|citron|citrons|'
    'limon|limones|amalfi lemon|meyer lemon|bio zitronen|zitronenschale|'
    'lemon zest',
  ),
  PictureWords(
    ItemGlyph('🍋‍🟩', 'produce'),
    'lime|limes|limette|limetten|limoen|limoenen|citron vert|'
    'citrons verts|lima|limas|key lime|kaffir lime|kaffir lime leaves|'
    'kaffirlimettenblatter',
  ),
  PictureWords(
    ItemGlyph('🍌', 'produce'),
    'banana|bananas|banane|bananen|banaan|platano|platanos|plantain|'
    'plantains|kochbanane|kochbananen|bakbanaan|banane plantain|banano|'
    'babybananen',
  ),
  PictureWords(
    ItemGlyph('🍉', 'produce'),
    'watermelon|watermelons|wassermelone|wassermelonen|watermeloen|'
    'pasteque|pasteques|sandia|sandias',
  ),
  PictureWords(
    ItemGlyph('🍈', 'produce'),
    'melon|melons|melone|melonen|meloen|meloenen|honeydew|'
    'honeydew melon|honigmelone|cantaloupe|cantaloup|cantaloupe melon|'
    'charentais|galia|galiamelone|netzmelone|melon miel|melon cantaloup|'
    'melon galia|melon piel de sapo|piel de sapo',
  ),
  PictureWords(
    ItemGlyph('🍇', 'produce'),
    'grape|grapes|traube|trauben|weintraube|weintrauben|druif|druiven|'
    'raisin|uva|uvas|tafeltrauben|white grapes|red grapes|raisins|'
    'rosinen|rozijnen|raisins secs|pasas|uvas pasas|sultanas|sultaninen|'
    'currants|korinthen|krenten|weinblatter|gefullte weinblatter',
  ),
  PictureWords(
    ItemGlyph('🫐', 'produce'),
    'blueberry|blueberries|heidelbeere|heidelbeeren|blaubeere|'
    'blaubeeren|bosbes|bosbessen|blauwe bessen|myrtille|myrtilles|'
    'arandano|arandanos|bilberry|bilberries|cranberry|cranberries|'
    'cranberrys|preiselbeeren|lingonberry|lingonberries|vossenbessen|'
    'airelle|airelles|canneberge|canneberges|currant|red currant|'
    'red currants|redcurrants|johannisbeere|johannisbeeren|aalbes|'
    'aalbessen|bes|bessen|groseille|groseilles|grosella|grosellas|'
    'blackcurrant|blackcurrants|black currants|cassis|zwarte bessen|'
    'elderberry|elderberries|holunderbeeren|vlierbessen|baies de sureau|'
    'bayas de sauco|aronia|aroniabeeren|goji|goji berries|gojibeeren|'
    'berries|beeren|beerenmischung|mixed berries|bessenmix|'
    'fruits rouges|frutos rojos|frutas del bosque|waldbeeren|'
    'bosvruchten|raspberry|raspberries|himbeere|himbeeren|framboos|'
    'frambozen|framboise|framboises|frambuesa|frambuesas|blackberry|'
    'blackberries|brombeere|brombeeren|braam|bramen|mure|mures|mora|'
    'moras|mulberry|mulberries|maulbeeren|moerbeien|loganberry|'
    'loganberries|tayberry|boysenberry|gooseberry|gooseberries|'
    'stachelbeeren|kruisbessen|groseilles a maquereau|uva espina|'
    'sea buckthorn|sanddorn|duindoorn|argousier|espino amarillo|sloe|'
    'sloes|schlehen|rowanberry|rowanberries|vogelbeeren|juniper berries|'
    'wacholderbeeren|jeneverbessen|baies de genievre|bayas de enebro|'
    'acai|sorbier|sorbier des oiseleurs|serbal|rote grutze|eberesche|'
    'beere|vogelbeere',
  ),
  PictureWords(
    ItemGlyph('🍓', 'produce'),
    'strawberry|strawberries|erdbeere|erdbeeren|aardbei|aardbeien|'
    'fraise|fraises|fresa|fresas|freson|fresones',
  ),
  PictureWords(
    ItemGlyph('🍒', 'produce'),
    'cherry|cherries|kirsche|kirschen|kers|kersen|cerise|cerises|cereza|'
    'cerezas|sour cherry|sour cherries|sauerkirsche|sauerkirschen|'
    'schattenmorellen|morellen|krieken|griotte|griottes|guinda|guindas|'
    'amarenakirschen|cocktail cherries',
  ),
  PictureWords(
    ItemGlyph('🍑', 'produce'),
    'peach|peaches|pfirsich|pfirsiche|perzik|perziken|peche|peches|'
    'melocoton|melocotones|durazno|nectarine|nectarines|nektarine|'
    'nektarinen|nectarina|nectarinas|apricot|apricots|aprikose|'
    'aprikosen|marille|marillen|abrikoos|abrikozen|abricot|abricots|'
    'albaricoque|albaricoques|plum|plums|pflaume|pflaumen|zwetschge|'
    'zwetschgen|zwetschke|zwetschken|pruim|pruimen|prune|prunes|ciruela|'
    'ciruelas|mirabelle|mirabellen|mirabelles|reineclaude|reineclauden|'
    'damson|damsons|saturn peach|plattpfirsich|paraguayo|paraguayos|'
    'dried apricots|getrocknete aprikosen|prunes dried|dried prunes|'
    'backpflaumen|gedroogde pruimen|pruneaux|ciruelas pasas',
  ),
  PictureWords(
    ItemGlyph('🥭', 'produce'),
    'mango|mangos|mangoes|mangue|mangues|mangostucke|mango chunks|'
    'dried mango',
  ),
  PictureWords(
    ItemGlyph('🍍', 'produce'),
    'pineapple|pineapples|ananas|ananasse|pina|pinas|pineapple chunks|'
    'ananasstucke|ananas in stukjes',
  ),
  PictureWords(
    ItemGlyph('🥥', 'produce'),
    'coconut|coconuts|kokosnuss|kokosnusse|kokos|kokosnoot|kokosnoten|'
    'noix de coco|coco|cocos|coconut milk|kokosmilch|kokosnussmilch|'
    'kokosmelk|lait de coco|leche de coco|coconut cream|kokoscreme|'
    'kokosroom|creme de coco|crema de coco|coconut water|kokoswasser|'
    'kokoswater|eau de coco|agua de coco|desiccated coconut|'
    'kokosraspeln|kokosflocken|geraspte kokos|noix de coco rapee|'
    'coco rallado|coconut flakes|coconut yogurt|kokosjoghurt',
  ),
  PictureWords(
    ItemGlyph('🥝', 'produce'),
    'kiwi|kiwis|kiwifruit|kiwi fruit|kiwifrucht|kiwi gold|gold kiwi',
  ),
  PictureWords(
    ItemGlyph('🍅', 'produce'),
    'tomato|tomatoes|tomate|tomaten|tomaat|tomates|tomaatjes|'
    'cherry tomatoes|cherry tomato|kirschtomaten|cherrytomaten|'
    'cocktailtomaten|cocktail tomatoes|cherrytomaatjes|kerstomaatjes|'
    'snoeptomaatjes|tomates cerises|tomates cerise|tomates cherry|'
    'tomate cherry|tomates cereza|rispentomaten|strauchtomaten|'
    'vine tomatoes|roma tomatoes|eiertomaten|romatomaten|plum tomatoes|'
    'beefsteak tomatoes|fleischtomaten|vleestomaten|tomates pera|'
    'tomates rama|tomates en grappe|sun dried tomatoes|'
    'getrocknete tomaten|zongedroogde tomaten|tomates sechees|'
    'tomates secos|canned tomatoes|dosentomaten|tomatenblokjes|'
    'gehackte tomaten|chopped tomatoes|tomate concassee|'
    'tomate triturado|tomates pelees|tomates pelados|peeled tomatoes|'
    'geschalte tomaten|gepelde tomaten|tomates coeur de boeuf|'
    'tomate coeur de boeuf',
  ),
  PictureWords(
    ItemGlyph('🍅', 'pantry'),
    'ketchup|tomato ketchup|tomatenketchup|tomato sauce|tomatensauce|'
    'tomatensosse|tomatensaus|sauce tomate|salsa de tomate|tomate frito|'
    'pastasauce|pasta sauce|pastasaus|sugo|marinara|arrabbiata|'
    'sauce bolognaise|bolognese sauce|salsa bolonesa|curry ketchup|'
    'currywurstsauce',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🫒', 'produce'),
    'olive|olives|oliven|olijf|olijven|oliva|olivas|aceituna|aceitunas|'
    'olive oil|olivenol|olijfolie|huile d olive|aceite de oliva|'
    'extra virgin olive oil|natives olivenol|olivenol extra vergine|'
    'kalamata|kalamata olives|green olives|black olives|grune oliven|'
    'schwarze oliven|olives noires|olives vertes|aceitunas verdes|'
    'aceitunas negras|tapenade',
  ),
  PictureWords(
    ItemGlyph('🍆', 'produce'),
    'eggplant|eggplants|aubergine|aubergines|berenjena|berenjenas|'
    'melanzane|baba ghanoush|baba ganoush',
  ),
  PictureWords(
    ItemGlyph('🥑', 'produce'),
    'avocado|avocados|avocat|avocats|aguacate|aguacates|palta|paltas|'
    'guacamole|guacamol',
  ),
  PictureWords(
    ItemGlyph('🥦', 'produce'),
    'broccoli|brokkoli|brocoli|brocolis|broccolini|bimi|cauliflower|'
    'blumenkohl|bloemkool|chou fleur|choux fleurs|coliflor|romanesco|'
    'karfiol',
  ),
  PictureWords(
    ItemGlyph('🥬', 'produce'),
    'lettuce|salad|salads|salat|kopfsalat|eisbergsalat|eisberg|iceberg|'
    'iceberg lettuce|romaine|romana|romanasalat|lollo rosso|'
    'lollo bionda|feldsalat|lamb s lettuce|veldsla|mache|canonigos|'
    'endive|endivie|endivien|endivias|andijvie|chicoree|chicory|witlof|'
    'chicoree witlof|radicchio|frisee|eichblattsalat|sla|kropsla|'
    'ijsbergsla|salade|laitue|laitues|batavia|lechuga|lechugas|ensalada|'
    'mixed salad|blattsalat|pflucksalat|babyspinat|baby spinach|spinach|'
    'spinat|blattspinat|rahmspinat|spinazie|epinard|epinards|espinaca|'
    'espinacas|kale|grunkohl|boerenkool|chou kale|col rizada|cabbage|'
    'kohl|weisskohl|weisskraut|rotkohl|rotkraut|blaukraut|wirsing|'
    'wirsingkohl|spitzkohl|kool|witte kool|rode kool|savooiekool|'
    'spitskool|chou|choux|chou blanc|chou rouge|chou vert|chou frise|'
    'col|repollo|lombarda|berza|chinese cabbage|chinakohl|chinese kool|'
    'chou chinois|col china|repollo chino|napa cabbage|pak choi|'
    'pak choy|bok choy|paksoi|pak soi|rucola|arugula|rocket|roquette|'
    'rucula|chard|mangold|snijbiet|blettes|bettes|acelgas|swiss chard|'
    'brussels sprouts|brussels sprout|rosenkohl|kohlsprossen|spruitjes|'
    'spruiten|choux de bruxelles|coles de bruselas|leek|leeks|lauch|'
    'porree|prei|poireau|poireaux|puerro|puerros|celery|stangensellerie|'
    'staudensellerie|bleekselderij|selderij|celeri|celeri branche|apio|'
    'celery sticks|kohlrabi|koolrabi|chou rave|colinabo|fennel|fenchel|'
    'venkel|fenouil|hinojo|artichoke|artichokes|artischocke|'
    'artischocken|artisjok|artichaut|artichauts|alcachofa|alcachofas|'
    'asparagus|spargel|asperge|asperges|esparrago|esparragos|'
    'green asparagus|white asparagus|gruner spargel|weisser spargel|'
    'mizuna|purslane|portulak|postelein|pourpier|verdolaga|dandelion|'
    'lowenzahn|paardenbloem|pissenlit|diente de leon|sauerkraut|'
    'zuurkool|choucroute|chucrut|kimchi|vegetables|gemuse|groente|'
    'groenten|legumes|verduras|hortalizas|vegetable mix|gemusemischung|'
    'suppengemuse|suppengrun|soepgroente|julienne|wokgemuse|wokgroente|'
    'achicoria|zuckerhut|sugar loaf|sugarloaf|sellerie',
  ),
  PictureWords(
    ItemGlyph('🥒', 'produce'),
    'cucumber|cucumbers|gurke|gurken|salatgurke|salatgurken|'
    'schlangengurke|minigurken|komkommer|komkommers|concombre|'
    'concombres|pepino|pepinos|zucchini|zucchinis|zucchino|courgette|'
    'courgettes|calabacin|calabacines|pickles|pickle|gherkins|'
    'gewurzgurken|essiggurken|cornichons|cornichon|augurk|augurken|'
    'pepinillos|pickled cucumbers|salzgurken|dill pickles',
  ),
  PictureWords(
    ItemGlyph('🫑', 'produce'),
    'bell pepper|bell peppers|peppers|paprika|paprikas|paprikaschote|'
    'paprikaschoten|spitzpaprika|gemusepaprika|red pepper|red peppers|'
    'green pepper|green peppers|yellow pepper|yellow peppers|'
    'sweet pepper|sweet peppers|pointed pepper|rote paprika|'
    'grune paprika|gelbe paprika|rode paprika|groene paprika|'
    'gele paprika|puntpaprika|poivron|poivrons|poivron rouge|'
    'poivron vert|poivron jaune|pimiento|pimientos|pimiento rojo|'
    'pimiento verde|pimiento amarillo|pimientos de padron|'
    'padron peppers|pimientos del piquillo|pimiento morron|morron',
  ),
  PictureWords(
    ItemGlyph('🌶', 'produce'),
    'chili|chilli|chilis|chilies|chillies|chili pepper|chili peppers|'
    'chilischoten|chilischote|peperoni|pfefferoni|jalapeno|jalapenos|'
    'habanero|habaneros|bird s eye chili|thai chili|piment|piments|'
    'piment d espelette|guindilla|guindillas|chile|chiles|'
    'chile de arbol|chipotle|chipotles|cayenne|cayennepfeffer|'
    'peperoncini|peperoncino|lombok|rode peper|spaanse peper|'
    'chili flakes|chiliflocken|chilivlokken|red pepper flakes|sriracha|'
    'sambal|sambal oelek|harissa|tabasco|hot sauce|chilisauce|'
    'chili sauce|sweet chili sauce|piri piri|poblano|poblanos|'
    'serrano chili|anaheim|anaheim pepper|chiles poblanos',
  ),
  PictureWords(
    ItemGlyph('🌽', 'produce'),
    'corn|sweetcorn|sweet corn|corn on the cob|mais|maiskolben|'
    'maiskorner|zuckermais|mais doux|epi de mais|elote|elotes|maiz|'
    'mazorca|mazorcas|maiz dulce|baby corn|babymais|canned corn|'
    'dosenmais|corn kernels',
  ),
  PictureWords(
    ItemGlyph('🥕', 'produce'),
    'carrot|carrots|karotte|karotten|mohre|mohren|mohrrube|mohrruben|'
    'rubli|wortel|wortels|wortelen|winterpeen|peen|carotte|carottes|'
    'zanahoria|zanahorias|baby carrots|bundmohren|carrot sticks',
  ),
  PictureWords(
    ItemGlyph('🫜', 'produce'),
    'beetroot|beetroots|beets|beet|rote bete|rote beete|rote ruben|'
    'randen|rode biet|rode bieten|biet|bieten|betterave|betteraves|'
    'remolacha|remolachas|radish|radishes|radieschen|radies|radijs|'
    'radijsjes|radis|rabano|rabanos|rettich|daikon|black radish|turnip|'
    'turnips|rube|ruben|weisse ruben|mairuben|raap|raapjes|meiraap|'
    'navet|navets|nabo|nabos|parsnip|parsnips|pastinake|pastinaken|'
    'pastinaak|panais|chirivia|chirivias|celeriac|knollensellerie|'
    'knolselderij|celeri rave|apionabo|apio nabo|swede|rutabaga|'
    'steckrube|steckruben|koolraap|salsify|schwarzwurzel|schwarzwurzeln|'
    'schorseneren|salsifis|salsifi|horseradish|meerrettich|kren|'
    'mierikswortel|raifort|rabano picante|jerusalem artichoke|'
    'topinambur|aardpeer|topinambour|tupinambo|yuca|cassava|maniok|'
    'parsley root|petersilienwurzel|wortelpeterselie|persil racine|'
    'raiz de perejil|wurzelpetersilie',
  ),
  PictureWords(
    ItemGlyph('🧄', 'produce'),
    'garlic|knoblauch|knoflook|ail|ajo|ajos|garlic cloves|'
    'knoblauchzehen|knoflookteentjes|gousses d ail|dientes de ajo|'
    'black garlic|schwarzer knoblauch|garlic bulb|knolle knoblauch',
  ),
  PictureWords(
    ItemGlyph('🧅', 'produce'),
    'onion|onions|zwiebel|zwiebeln|ui|uien|uitjes|oignon|oignons|'
    'cebolla|cebollas|red onion|red onions|rote zwiebeln|rode uien|'
    'oignon rouge|cebolla morada|cebolla roja|white onions|'
    'gemusezwiebel|gemusezwiebeln|shallot|shallots|schalotte|schalotten|'
    'sjalot|sjalotten|echalote|echalotes|chalota|chalotas|spring onion|'
    'spring onions|scallion|scallions|green onions|fruhlingszwiebel|'
    'fruhlingszwiebeln|lauchzwiebeln|bosui|lente uitjes|oignon nouveau|'
    'oignons nouveaux|cebolleta|cebolletas|cebollino tierno|'
    'pearl onions|perlzwiebeln|zilveruitjes|silverskin onions|'
    'fried onions|rostzwiebeln|gebakken uitjes|onion rings|zwiebelringe',
  ),
  PictureWords(
    ItemGlyph('🥔', 'produce'),
    'potato|potatoes|kartoffel|kartoffeln|erdapfel|erdapfeln|grumbeere|'
    'aardappel|aardappelen|aardappels|krieler|krielaardappelen|'
    'pomme de terre|pommes de terre|patata|patatas|papa|papas|'
    'baby potatoes|drillinge|new potatoes|fruhkartoffeln|baked potatoes|'
    'ofenkartoffeln|mashed potatoes|kartoffelpuree|kartoffelbrei|'
    'stampot|aardappelpuree|puree de pommes de terre|pure de patatas|'
    'pomme duchesse|kartoffelklosse|kartoffelknodel|potato dumplings|'
    'gnocchi di patate|rosti|roesti|hash browns|kartoffelgratin|'
    'gratin dauphinois|potato gratin|potato wedges|kartoffelspalten|'
    'kartoffelecken|aardappelpartjes|croquettes de pommes de terre|'
    'potato croquettes|kartoffelkroketten',
  ),
  PictureWords(
    ItemGlyph('🍠', 'produce'),
    'sweet potato|sweet potatoes|susskartoffel|susskartoffeln|'
    'zoete aardappel|zoete aardappelen|bataat|patate douce|'
    'patates douces|boniato|boniatos|batata|batatas|camote|camotes|yam|'
    'yams|igname',
  ),
  PictureWords(
    ItemGlyph('🍄', 'produce'),
    'mushroom|mushrooms|pilz|pilze|champignon|champignons|paddenstoel|'
    'paddenstoelen|champinon|champinones|seta|setas|hongos|'
    'brown mushrooms|braune champignons|kastanjechampignons|porcini|'
    'steinpilz|steinpilze|eekhoorntjesbrood|cepes|cepe|boletus|'
    'chanterelle|chanterelles|pfifferling|pfifferlinge|cantharellen|'
    'girolles|rebozuelos|shiitake|shiitakepilze|oyster mushrooms|'
    'austernpilze|oesterzwammen|pleurotes|setas de ostra|kraterellen|'
    'morels|morcheln|morilles|enoki|king oyster|kraterpilze|'
    'kraeuterseitling|krauterseitlinge|portobello|portobellos|truffle|'
    'truffles|truffel|truffels|truffe|truffes|trufa|trufas|truffel olie|'
    'mixed mushrooms|pilzmischung|wild mushrooms|waldpilze|'
    'champignons de paris|eierschwammerl|eierschwammerln',
  ),
  PictureWords(
    ItemGlyph('🫚', 'produce'),
    'ginger|ingwer|gember|gingembre|jengibre|ginger root|ingwerwurzel|'
    'gemberwortel|galangal|galgant|laos|curcuma root|turmeric root|'
    'kurkumawurzel|fresh turmeric',
  ),
  PictureWords(
    ItemGlyph('🫛', 'produce'),
    'peas|pea|erbsen|erbse|erwten|erwtjes|doperwten|petits pois|'
    'petit pois|pois|guisantes|guisante|arvejas|green peas|grune erbsen|'
    'frozen peas|tiefkuhlerbsen|tk erbsen|diepvries erwten|sugar snap|'
    'sugar snaps|sugar snap peas|snow peas|mangetout|zuckerschoten|'
    'zuckererbsen|kaiserschoten|peultjes|peulen|sugarsnaps|'
    'pois gourmands|pois mange tout|tirabeques|green beans|grune bohnen|'
    'prinzessbohnen|buschbohnen|stangenbohnen|brechbohnen|schnittbohnen|'
    'keniabohnen|sperziebonen|snijbonen|haricots verts|haricot vert|'
    'judias verdes|judia verde|vainas|french beans|runner beans|'
    'string beans|broad beans|dicke bohnen|saubohnen|tuinbonen|feves|'
    'habas|edamame|zuckerschote|erbsenschote|erbsenschoten',
  ),
  PictureWords(
    ItemGlyph('🫘', 'pantry'),
    'beans|bean|bohnen|bonen|haricots|haricots secs|frijoles|alubias|'
    'judias|kidney beans|kidneybohnen|kidneybonen|haricots rouges|'
    'alubias rojas|frijoles rojos|black beans|schwarze bohnen|'
    'zwarte bonen|haricots noirs|frijoles negros|white beans|'
    'weisse bohnen|witte bonen|cannellini|cannellini beans|borlotti|'
    'pinto beans|baked beans|bruine bonen|butter beans|lima beans|'
    'limabohnen|mung beans|mungbohnen|mungbonen|soybeans|soy beans|'
    'sojabohnen|sojabonen|chickpea|chickpeas|kichererbse|kichererbsen|'
    'kikkererwten|kikkererwt|pois chiche|pois chiches|garbanzo|'
    'garbanzos|lentil|lentils|linse|linsen|linzen|lentille|lentilles|'
    'lenteja|lentejas|red lentils|rote linsen|rode linzen|'
    'lentilles corail|lentejas rojas|beluga lentils|belugalinsen|'
    'puy lentils|split peas|schalerbsen|spliterwten|pois casses|'
    'guisantes secos|lupins|lupinen|lupini|refried beans|'
    'frijoles refritos|chili beans|azuki|adzuki|edamame beans|pulses|'
    'hulsenfruchte|peulvruchten|legumineuses|legumbres|chickpea flour|'
    'kichererbsenmehl|lentil pasta|bean salad|bohnensalat|bonensalade',
  ),
  PictureWords(
    ItemGlyph('🌱', 'produce'),
    'sprouts|sprossen|kiemen|germes|germinados|brotes|bean sprouts|'
    'sojasprossen|tauge|alfalfa|alfalfa sprouts|alfalfasprossen|cress|'
    'kresse|gartenkresse|tuinkers|kers sla|cresson|berros|watercress|'
    'brunnenkresse|waterkers|microgreens|keimlinge|shoots|pea shoots|'
    'erbsensprossen|radish sprouts|radieschensprossen|lentil sprouts|'
    'mung bean sprouts|sprosse|bambussprosse|keime|bohnenkeime|'
    'sojakeime',
  ),
  PictureWords(
    ItemGlyph('🌿', 'produce'),
    'herbs|krauter|kraeuter|kruiden|herbes|fines herbes|hierbas|'
    'herbes de provence|krauter der provence|italian herbs|'
    'italienische krauter|italiaanse kruiden|tk krauter|basil|basilikum|'
    'basilicum|basilic|albahaca|parsley|petersilie|peterselie|persil|'
    'perejil|flat leaf parsley|glatte petersilie|krause petersilie|mint|'
    'minze|pfefferminze|munt|pepermunt|menthe|menta|hierbabuena|'
    'peppermint|spearmint|coriander|cilantro|koriander|korianderblatter|'
    'coriandre|dill|dille|aneth|eneldo|rosemary|rosmarin|rozemarijn|'
    'romarin|romero|thyme|thymian|tijm|thym|tomillo|lemon thyme|'
    'zitronenthymian|chives|schnittlauch|bieslook|ciboulette|cebollino|'
    'sage|salbei|salie|sauge|salvia|oregano|origano|oregan|marjoram|'
    'majoran|marjolein|marjolaine|mejorana|tarragon|estragon|chervil|'
    'kerbel|kervel|cerfeuil|perifollo|lovage|liebstock|maggikraut|lavas|'
    'liveche|levistico|bay leaf|bay leaves|lorbeer|lorbeerblatt|'
    'lorbeerblatter|laurier|laurierblad|laurierblaadjes|'
    'feuilles de laurier|laurel|hojas de laurel|lemongrass|zitronengras|'
    'citroengras|citronnelle|hierba limon|curry leaves|curryblatter|'
    'shiso|thai basil|thai basilikum|sorrel|sauerampfer|zuring|oseille|'
    'acedera|borage|borretsch|bernagie|bourrache|borraja|wild garlic|'
    'barlauch|daslook|ail des ours|ajo de oso|ajo silvestre|'
    'stinging nettle|nettle|nettles|brennnessel|brennnesseln|brandnetel|'
    'ortie|ortiga|herb pots|krautertopf|kruidenplant|woodruff|'
    'waldmeister|lievevrouwebedstro|asperule|hyssop|ysop|vervain|'
    'eisenkraut|mugwort|beifuss|savory|bohnenkraut|bonenkruid|sarriette|'
    'ajedrea|fennel fronds|epazote|cilantro fresco|hierbas provenzales|'
    'garden herbs|melisse|melisa|zitronenmelisse|citroenmelisse|'
    'lemon balm|hierba de limon|toronjil|liebstockel|currykraut|'
    'pimpinelle|dillspitzen|koriandergrun|fenchelgrun|petersiliengrun',
  ),
  PictureWords(
    ItemGlyph('🥗', 'produce'),
    'salad mix|salatmischung|slamix|melange de salade|mesclun|'
    'ensalada mixta|coleslaw|krautsalat|koolsla|kartoffelsalat|'
    'potato salad|aardappelsalade|salade de pommes de terre|'
    'ensalada de patata|ensaladilla rusa|nudelsalat|pasta salad|'
    'pastasalade|salade de pates|ensalada de pasta|tabbouleh|taboule|'
    'caesar salad|caesar salat|greek salad|griechischer salat|bowl|'
    'buddha bowl|poke bowl|fertigsalat|salade composee|wurstsalat|'
    'eiersalat|egg salad|thunfischsalat|tuna salad|fleischsalat|'
    'heringssalat|huzarensalade|rundvleessalade|kipsalade|selleriesalat|'
    'waldorf salad|salade nicoise',
  ),
  PictureWords(
    ItemGlyph('🥜', 'snacks'),
    'peanut|peanuts|erdnuss|erdnusse|pinda|pindas|apenootjes|cacahuete|'
    'cacahuetes|cacahuate|cacahuates|arachide|arachides|mani|'
    'peanut butter|erdnussbutter|erdnussmus|pindakaas|'
    'beurre de cacahuete|beurre de cacahuetes|beurre d arachide|'
    'crema de cacahuete|mantequilla de cacahuete|mantequilla de mani|'
    'crema de mani|nuts|nusse|nuss|noten|nootjes|noix|nueces|'
    'frutos secos|fruits secs|mixed nuts|nussmischung|notenmix|'
    'melange de noix|almonds|almond|mandeln|mandel|amandelen|amandel|'
    'amandes|amande|almendras|almendra|ground almonds|gemahlene mandeln|'
    'amandes en poudre|almendra molida|almond flakes|mandelblattchen|'
    'amandelschaafsel|amandes effilees|almendra laminada|almond butter|'
    'mandelmus|amandelpasta|puree d amande|cashews|cashew|cashewkerne|'
    'cashewnoten|noix de cajou|anacardos|walnut|walnuts|walnusse|'
    'walnusskerne|walnoten|cerneaux de noix|nueces de nogal|pistachio|'
    'pistachios|pistazien|pistachenoten|pistaches|pistachos|pecan|'
    'pecans|pekannusse|pecannoten|noix de pecan|nueces pecanas|'
    'macadamia|macadamias|macadamianusse|brazil nuts|paranusse|'
    'paranoten|noix du bresil|nueces de brasil|pine nuts|pinienkerne|'
    'pijnboompitten|pignons|pignons de pin|pinones|trail mix|'
    'studentenfutter|studentenhaver|mendiant|nut mix|cashewmus|'
    'erdnusse gesalzen|salted peanuts|nut butter|nussmus',
  ),
  PictureWords(
    ItemGlyph('🌰', 'snacks'),
    'chestnut|chestnuts|marone|maronen|esskastanien|kastanien|kastanje|'
    'kastanjes|tamme kastanjes|marron|marrons|chataigne|chataignes|'
    'castana|castanas|hazelnut|hazelnuts|haselnuss|haselnusse|'
    'haselnusskerne|hazelnoot|hazelnoten|noisette|noisettes|avellana|'
    'avellanas|ground hazelnuts|gemahlene haselnusse|acorn|eicheln|'
    'water chestnut|water chestnuts|wasserkastanien|kastanie|'
    'wasserkastanie',
  ),
  PictureWords(
    ItemGlyph('🍝', 'pantry'),
    'pasta|nudeln|nudel|pasta nudeln|teigwaren|deegwaren|pates|fideos|'
    'fideo|macarrones|spaghetti|spaghettis|spaghettini|espagueti|'
    'espaguetis|penne|penne rigate|fusilli|rotini|spirelli|macaroni|'
    'makkaroni|maccheroni|lasagne|lasagna|lasana|lasagneplatten|'
    'lasagnebladen|tagliatelle|tagliatelli|fettuccine|fettucine|'
    'linguine|pappardelle|farfalle|rigatoni|tortiglioni|ditalini|'
    'orecchiette|vermicelli|vermicelles|conchiglie|conchiglioni|'
    'cannelloni|canelones|fregola|fregola sarda|orzo|kritharaki|risoni|'
    'ziti|bucatini|tricolor spirals|jumbo shells|fleckerl|casarecce|'
    'gnocchetti|gnocchetti sardi|mafaldine|cavatelli|strozzapreti|'
    'trofie|paccheri|gigli|campanelle|gemelli|lumache|acini di pepe|'
    'malloreddus|capellini|radiatori|cavatappi|anelli|stelline|'
    'alphabet pasta|buchstabennudeln|letterpasta|gnocchi|spatzle|'
    'spaetzle|knopfle|schupfnudeln|bandnudeln|hornchennudeln|'
    'spiralnudeln|suppennudeln|eiernudeln|egg noodles|eiernoedels|'
    'nouilles aux oeufs|fideos de huevo|tallarines|tallarin|noodles|'
    'noedels|nouilles|pasta shells|muscheln nudeln|wholewheat pasta|'
    'vollkornnudeln|volkorenpasta|gluten free pasta|glutenfreie nudeln|'
    'tortelloni|tortellini|ravioli|raviolis|ravioles|agnolotti|'
    'cappelletti|mezzelune|fresh pasta|frische nudeln|verse pasta|'
    'pates fraiches|pasta fresca|egg noodle|nouille',
  ),
  PictureWords(
    ItemGlyph('🍜', 'international'),
    'ramen|instant noodles|instantnudeln|mie|mie nudeln|mienoedels|'
    'mie noedels|nouilles chinoises|fideos chinos|udon|udon noodles|'
    'soba|soba noodles|pho|rice noodles|reisnudeln|rijstnoedels|'
    'nouilles de riz|fideos de arroz|glass noodles|glasnudeln|'
    'glasnoedels|vermicelles de riz|fideos de cristal|yakisoba|'
    'ramen noodles|cup noodles|noodle soup|nudelsuppe|wok noodles|'
    'woknudeln|woknoedels|laksa|pad thai',
  ),
  PictureWords(
    ItemGlyph('🍚', 'pantry'),
    'rice|reis|rijst|riz|arroz|basmati|basmati rice|basmatireis|'
    'basmatirijst|riz basmati|arroz basmati|jasmine rice|jasminreis|'
    'jasmijnrijst|riz jasmin|arroz jazmin|long grain rice|langkornreis|'
    'langkorrelrijst|riz long|arroz largo|wholegrain rice|brown rice|'
    'naturreis|vollkornreis|zilvervliesrijst|riz complet|arroz integral|'
    'wild rice|wildreis|wilde rijst|riz sauvage|arroz salvaje|risotto|'
    'risotto rice|risottoreis|risottorijst|arborio|carnaroli|'
    'paella rice|arroz bomba|arroz redondo|sushi rice|sushireis|'
    'sushirijst|riz a sushi|arroz para sushi|parboiled rice|'
    'parboiled reis|kookzakjes rijst|boil in bag rice|kochbeutelreis|'
    'rice cooker|reiskocher|rijstkoker',
  ),
  PictureWords(
    ItemGlyph('🍘', 'snacks'),
    'rice cakes|rice cake|reiswaffeln|reiswaffel|rijstwafels|rijstwafel|'
    'galettes de riz|galette de riz|tortitas de arroz|tortas de arroz|'
    'rice crackers|reiscracker|rijstcrackers|senbei|corn cakes|'
    'maiswaffeln|maiswafels',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍙', 'international'),
    'onigiri|rice ball|rice balls|reisballchen',
  ),
  PictureWords(
    ItemGlyph('🌾', 'pantry'),
    'flour|mehl|weizenmehl|dinkelmehl|roggenmehl|vollkornmehl|meel|'
    'bloem|tarwebloem|tarwemeel|zelfrijzend bakmeel|farine|'
    'farine de ble|harina|harina de trigo|plain flour|all purpose flour|'
    'self raising flour|bread flour|wholemeal flour|whole wheat flour|'
    'spelt flour|rye flour|semolina|griess|gries|hartweizengriess|'
    'weizengriess|griesmeel|semoule|semola|semolina fine|'
    'durum wheat semolina|spelt semolina|polenta|maisgriess|maismeel|'
    'cornmeal|harina de maiz|maizena|cornstarch|corn starch|cornflour|'
    'speisestarke|starke|fecule|fecule de mais|almidon de maiz|'
    'potato starch|kartoffelstarke|aardappelzetmeel|bulgur|bulgur fine|'
    'coarse bulgur|couscous|whole wheat couscous|quinoa|millet|hirse|'
    'gierst|millet grains|mijo|amaranth|amarant|amaranto|buckwheat|'
    'buchweizen|boekweit|sarrasin|ble noir|trigo sarraceno|barley|'
    'gerste|gerst|orge|cebada|pearl barley|graupen|parelgort|orge perle|'
    'cebada perlada|spelt|dinkel|epeautre|espelta|grunkern|freekeh|teff|'
    'oat bran|haferkleie|haverzemelen|son d avoine|salvado de avena|'
    'wheat bran|weizenkleie|tarwezemelen|son de ble|salvado de trigo|'
    'bran|kleie|zemelen|son|salvado|breadcrumbs|bread crumbs|paniermehl|'
    'semmelbrosel|paneermeel|chapelure|pan rallado|panko|wheat|tarwe|'
    'ble|trigo|grain|grains|getreide|granen|cereales en grain|'
    'wheat germ|weizenkeime|tarwekiemen|yeast|hefe|trockenhefe|'
    'frischhefe|gist|droge gist|levure|levure boulangere|levadura|'
    'baking powder|backpulver|bakpoeder|levure chimique|'
    'polvo de hornear|levadura quimica|baking soda|natron|bicarbonate|'
    'bicarbonato|sourdough starter|sauerteig|zuurdesem|levain|'
    'masa madre|pizza dough|pizzateig|pizzadeeg|pate a pizza|'
    'masa de pizza|shortcrust pastry|murbeteig|kruimeldeeg|pate brisee|'
    'masa quebrada|yeast dough|hefeteig|gistdeeg|pate levee|'
    'masa de levadura|tortilla dough|masa harina|masa|filo pastry|'
    'filoteig|yufkateig|filodeeg|pate filo|masa filo',
  ),
  PictureWords(
    ItemGlyph('🥣', 'pantry'),
    'cereal|cereals|breakfast cereal|fruhstucksflocken|'
    'fruhstuckscerealien|ontbijtgranen|cereales|cereales de desayuno|'
    'cornflakes|corn flakes|maisflocken|copos de maiz|muesli|musli|'
    'granola|crunchy muesli|knuspermusli|oats|oat flakes|rolled oats|'
    'porridge oats|haferflocken|haver|havermout|havervlokken|'
    'flocons d avoine|copos de avena|avena|oatmeal|porridge|haferbrei|'
    'pap|gachas|overnight oats|cheerios|chocapic|special k|weetabix|'
    'rice krispies|puffed rice|puffreis|gepofte rijst|riz souffle|'
    'arroz inflado|smacks|frosties|cruesli|brinta|bircher muesli|'
    'birchermuesli|cereal bars|musliriegel|mueslireep|'
    'barres de cereales|barritas de cereales|oat flakes bar|'
    'granola bars',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍲', 'pantry'),
    'soup|soups|suppe|suppen|soep|soepen|soupe|soupes|potage|veloute|'
    'sopa|sopas|crema de verduras|stew|stews|eintopf|eintopfe|stoofpot|'
    'stoofvlees|ragout|ragu|guiso|estofado|broth|bruhe|huhnerbruhe|'
    'gemusebruhe|rinderbruhe|bouillon|bouillons|caldo|caldos|stock|'
    'stock cubes|bouillon cubes|bruhwurfel|bouillonblokjes|'
    'cubes de bouillon|pastillas de caldo|fond|kalbsfond|fischfond|'
    'fumet|consomme|gazpacho|salmorejo|minestrone|goulash|gulasch|'
    'gulaschsuppe|goulashsoep|chili con carne|soljanka|borscht|borsjt|'
    'ramen broth|dashi|miso soup|misosuppe|misosoep|tomato soup|'
    'tomatensuppe|tomatensoep|chicken soup|huhnersuppe|kippensoep|'
    'erwtensoep|snert|linsensuppe|kartoffelsuppe|clam chowder|chowder|'
    'bisque|lobster bisque|instant soup|tutensuppe|tutensuppen|'
    'cup a soup|soepje|ratatouille|pot au feu|cassoulet|irish stew|'
    'feijoada|curry soup|goulasch|gulash|gulasch vom rind',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🥫', 'pantry'),
    'canned|can|cans|tin|tins|tinned|dose|dosen|konserve|konserven|blik|'
    'blikken|conserve|conserves|lata|latas|conserva|conservas|enlatado|'
    'enlatados|canned goods|canned food|dosengericht|'
    'ravioli in der dose|ravioli dose|tomato paste|tomatenmark|'
    'tomatenpuree|concentre de tomates|concentre de tomate|'
    'pasta de tomate|tomate concentrado|passata|passierte tomaten|'
    'gezeefde tomaten|coulis de tomates|tomate tamizado|canned soup|'
    'dosensuppe',
  ),
  PictureWords(
    ItemGlyph('🫙', 'pantry'),
    'jar|jars|glas|einmachglas|einmachglaser|weckglas|weckglaser|'
    'weckpot|weckpotten|bocal|bocaux|tarro|tarros|frasco|frascos|'
    'mason jar|sauce|sauces|sosse|sossen|sauce mix|saucenbinder|saus|'
    'sauzen|salsa|salsas|dressing|dressings|salatdressing|salatsosse|'
    'slasaus|sauce salade|aderezo|vinaigrette|pesto|pesto rosso|'
    'pesto genovese|gravy|bratensosse|bratensauce|jus de viande|'
    'jus de roti|salsa de carne|remoulade|remouladensosse|aioli|alioli|'
    'mayonnaise|mayo|mayonaise|mayonesa|mahonesa|salad cream|mustard|'
    'senf|mosterd|moutarde|mostaza|dijon mustard|dijonsenf|dijonmosterd|'
    'moutarde de dijon|mostaza de dijon|wholegrain mustard|'
    'grainy mustard|kornigsenf|moutarde a l ancienne|bbq sauce|'
    'barbecue sauce|barbecuesauce|grillsauce|sauce barbecue|'
    'salsa barbacoa|hollandaise|sauce hollandaise|salsa holandesa|'
    'bechamel|bechamelsosse|bechamelsauce|sauce bechamel|salsa bechamel|'
    'cocktailsauce|cocktail sauce|knoblauchsauce|garlic sauce|'
    'knoflooksaus|sauce a l ail|tartar sauce|sauce tartare|'
    'salsa tartara|burger sauce|burgersauce|currysauce|curry sauce|'
    'satesaus|satay sauce|pindasaus|peanut sauce|teriyaki|'
    'teriyaki sauce|hoisin|hoisin sauce|oyster sauce|austernsauce|'
    'oestersaus|fish sauce|fischsauce|vissaus|nuoc mam|worcestershire|'
    'worcestershire sauce|worcestersauce|chutney|chutneys|mango chutney|'
    'relish|pickle relish|ajvar|hummus|houmous|humus|hummus classic|'
    'tzatziki|tsatsiki|zaziki|taramasalata|dip|dips|salsa dip|kase dip|'
    'dipsauce|capers|kapern|kappertjes|capres|alcaparras|pickled onions|'
    'silberzwiebeln|mixed pickles|piccalilly|piccalilli|applesauce|'
    'apple sauce|apfelmus|appelmoes|compote de pommes|'
    'compota de manzana|pompoenpitten pasta|tahini|tahina|tahin|'
    'sesame paste|sesampaste|sesampasta|sesame tahini|anchovy paste|'
    'sardellenpaste|ansjovispasta|tomato puree pasta|tapenade noir|'
    'pickled vegetables|eingelegtes gemuse|ingelegde groenten|'
    'bean paste|curry paste|currypaste|currypasta|pate de curry|'
    'pasta de curry|achiote paste|mole|mole paste|chipotle paste|'
    'harissa paste|gochujang|doenjang|sambal paste|tom yum paste|'
    'red curry paste|green curry paste|rote currypaste|grune currypaste|'
    'majonase',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🧂', 'pantry'),
    'salt|salz|zout|sel|sal|sea salt|meersalz|zeezout|sel de mer|'
    'sal marina|fleur de sel|table salt|speisesalz|tafelzout|sel fin|'
    'sal fina|iodised salt|jodsalz|gejodeerd zout|herb salt|krautersalz|'
    'kruidenzout|sel aux herbes|pink salt|himalayasalz|spices|spice|'
    'gewurze|gewurz|gewurzmischung|kruiden mix|kruidenmix|epices|epice|'
    'especias|especia|seasoning|seasonings|seasoning mix|wurzmischung|'
    'kruidenmengsel|assaisonnement|sazonador|condimento|pepper|'
    'black pepper|white pepper|peppercorns|pfeffer|schwarzer pfeffer|'
    'weisser pfeffer|pfefferkorner|peper|zwarte peper|witte peper|'
    'peperkorrels|poivre|poivre noir|poivre blanc|poivre en grains|'
    'pimienta|pimienta negra|pimienta blanca|pimienta en grano|'
    'sichuan pepper|szechuan pepper|sichuan peppercorns|'
    'pink peppercorns|cumin|kreuzkummel|kummel|caraway|komijn|karwij|'
    'cumin en poudre|carvi|comino|alcaravea|ground cumin|cumin seeds|'
    'turmeric|kurkuma|curcuma|paprika powder|paprikapulver|'
    'paprika edelsuss|paprika rosenscharf|gerauchertes paprikapulver|'
    'smoked paprika|sweet paprika|hot paprika|paprikapoeder|'
    'paprika en poudre|pimenton|pimenton dulce|pimenton picante|'
    'pimenton de la vera|cinnamon|zimt|zimtstangen|kaneel|kaneelstokjes|'
    'cannelle|canela|cinnamon sticks|ground cinnamon|nutmeg|muskat|'
    'muskatnuss|nootmuskaat|muscade|noix de muscade|nuez moscada|cloves|'
    'gewurznelken|kruidnagel|kruidnagels|clous de girofle|clavos|clavo|'
    'ground cloves|cardamom|kardamom|kardemom|cardamome|cardamomo|'
    'allspice|piment gewurz|nelkenpfeffer|piment de la jamaique|'
    'pimienta de jamaica|star anise|sternanis|steranijs|anis etoile|'
    'badiane|anis estrellado|anise|anis|aniseed|fennel seeds|'
    'fenchelsamen|venkelzaad|graines de fenouil|semillas de hinojo|'
    'coriander seeds|koriandersamen|korianderzaad|mustard seeds|'
    'senfsaat|senfkorner|mosterdzaad|saffron|safran|saffraan|azafran|'
    'saffron threads|chili powder|chilipulver|chilipoeder|'
    'piment en poudre|chile en polvo|curry powder|currypulver|'
    'kerriepoeder|curry en poudre|curry en polvo|garam masala|'
    'ras el hanout|za atar|zaatar|sumac|sumach|five spice|'
    'five spice powder|funf gewurze pulver|garlic powder|'
    'knoblauchpulver|knoflookpoeder|ail en poudre|ajo en polvo|'
    'onion powder|zwiebelpulver|uienpoeder|oignon en poudre|'
    'cebolla en polvo|ginger powder|ingwerpulver|gemberpoeder|'
    'gingembre en poudre|jengibre molido|cinnamon powder|zimtpulver|'
    'kaneelpoeder|cannelle en poudre|canela molida|cayenne pepper|'
    'chili flakes ground|shichimi|shichimi togarashi|togarashi|cajun|'
    'cajun spice|bbq rub|dry rub|grillgewurz|barbecuekruiden|'
    'steak seasoning|steakgewurz|hahnchengewurz|kipkruiden|'
    'taco seasoning|fajita seasoning|tacokruiden|gyros gewurz|'
    'gyroskruiden|bratkartoffelgewurz|pommesgewurz|fritessaus kruiden|'
    'aromat|maggi|maggi wurze|fondor|vegeta|msg|glutamate|nasi kruiden|'
    'bami kruiden|speculaaskruiden|lebkuchengewurz|speculoos spice|'
    'pumpkin spice|mixed spice|quatre epices|herbes salees',
  ),
  PictureWords(
    ItemGlyph('🍯', 'spreads'),
    'honey|honig|honing|miel|acacia honey|akazienhonig|blutenhonig|'
    'waldhonig|bloemenhoning|miel d acacia|miel de flores|manuka honey|'
    'manukahonig|syrup|syrups|sirup|siroop|sirop|sirope|jarabe|'
    'maple syrup|ahornsirup|ahornsiroop|sirop d erable|sirope de arce|'
    'agave|agave syrup|agavendicksaft|agavesiroop|sirop d agave|'
    'sirope de agave|golden syrup|zuckerrubensirup|rubensirup|'
    'rubenkraut|appelstroop|perenstroop|molasses|melasse|melaza|treacle|'
    'black treacle|date syrup|dattelsirup|dadelsiroop|rice syrup|'
    'reissirup|elderflower syrup|holunderblutensirup|vlierbloesemsiroop|'
    'sirop de sureau|cordial|lemon cordial|grenadine|limonadensirup|'
    'diksap|ranja|sirop de menthe|pflaumenmus|powidl|zwetschgenmus|'
    'apfelkraut',
  ),
  PictureWords(
    ItemGlyph('🍯', 'spreads'),
    'jam|jams|marmelade|marmeladen|marmalade|orange marmalade|'
    'orangenmarmelade|konfiture|konfiture extra|fruchtaufstrich|'
    'confiture|confitures|mermelada|mermeladas|jelly|jellies|gelee|'
    'gelees|jalea|jaleas|preserves|aardbeienjam|jam extra|'
    'confiture de fraises|mermelada de fresa|erdbeermarmelade|'
    'erdbeerkonfiture|aprikosenmarmelade|kirschmarmelade|'
    'himbeermarmelade|compote|compotes|kompott|compota|compotas|'
    'apfelkompott|stewed fruit|quince jelly|quittengelee|kweeperengelei|'
    'quince paste|membrillo|dulce de membrillo|pate de coing|'
    'fruit spread|fruit butter|apple butter|lemon curd|'
    'zitronencreme aufstrich|spread|spreads|aufstrich|brotaufstrich|'
    'smeersel|broodbeleg|pate a tartiner|crema untable|untable|'
    'veggie spread|gemuseaufstrich|groentespread|vegetable spread|'
    'herb spread|bean spread|chickpea spread|lentil spread|pea spread|'
    'pumpkin seed spread|caramel spread|karamellaufstrich|karamelcreme|'
    'dulce de leche|biscoff spread|speculoospasta|marmite|vegemite|'
    'cenovis|hagelslag|vlokken|chocoladehagel|muisjes|pindakaasje',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍫', 'snacks'),
    'chocolate|chocolates|schokolade|schoki|schokoladentafel|chocolade|'
    'chocola|chocolat|chocolats|bonbons au chocolat|cocoa|kakao|cacao|'
    'cocoa powder|kakaopulver|backkakao|cacaopoeder|cacao en poudre|'
    'cacao en polvo|hot chocolate|trinkschokolade|heisse schokolade|'
    'warme chocolademelk|chocolat chaud|chocolate caliente|cola cao|'
    'nesquik|ovomaltine|ovaltine|dark chocolate|zartbitterschokolade|'
    'bitterschokolade|pure chocolade|chocolat noir|chocolate negro|'
    'milk chocolate|vollmilchschokolade|milchschokolade|melkchocolade|'
    'chocolat au lait|chocolate con leche|white chocolate|'
    'weisse schokolade|witte chocolade|chocolat blanc|chocolate blanco|'
    'baking chocolate|kuverture|kuvertuere|couverture|chocolate chips|'
    'schokotropfen|schokostuckchen|chocoladedruppels|'
    'pepites de chocolat|pepitas de chocolate|chocolate bar|'
    'chocolate bars|schokoriegel|chocoladereep|barre chocolatee|'
    'barrita de chocolate|pralines|pralinen|pralinees|bombones|'
    'chocolate truffles|truffes au chocolat|trufas de chocolate|nougat|'
    'nugat|noga|turron|nutella|nuss nougat creme|nuss nougat|'
    'nougatcreme|hazelnut spread|chocolate spread|'
    'chocolate hazelnut spread|schokocreme|schokoaufstrich|chocopasta|'
    'hazelnootpasta|pate a tartiner chocolat|crema de cacao|'
    'crema de chocolate|nocilla|kinder schokolade|ferrero|milka|lindt|'
    'ritter sport|toblerone|kitkat|kit kat|snickers|mars|twix|bounty|'
    'm ms|smarties|maltesers|duplo|hanuta|yogurette|after eight|'
    'mon cheri|raffaello|rocher|merci|ferrero rocher|tony s chocolonely|'
    'tonys|cote d or|chocolate eggs|schokoeier|chocolade eitjes|'
    'schoko osterhasen|osterhase|chocolate easter bunny|chocoladeletter|'
    'sinterklaas chocolade|adventskalender|advent calendar|'
    'lebkuchen schoko|cacao nibs|kakaonibs|eggnog truffles|'
    'eierlikor pralinen|schokoherz|chocolate heart|schokokuss|'
    'schokokusse|schaumkuss|schaumkusse',
  ),
  PictureWords(
    ItemGlyph('🍬', 'snacks'),
    'candy|candies|sweets|bonbon|bonbons sucres|sussigkeiten|zuckerl|'
    'snoep|snoepjes|snoepgoed|bonbons|friandises|confiserie|caramelos|'
    'caramelo|golosinas|chuches|chucherias|gummies|gummy bears|'
    'gummibarchen|gummibaren|fruchtgummi|fruchtgummis|weingummi|'
    'weingummis|gummibeertjes|winegums|oursons|bonbons gelifies|'
    'gominolas|ositos de goma|haribo|goldbaren|katjes|fruittella|mentos|'
    'tic tac|liquorice|licorice|lakritz|lakritze|drop|dropjes|'
    'zoute drop|reglisse|regaliz|marshmallow|marshmallows|mausespeck|'
    'guimauve|guimauves|nubes|marshmallow treats|toffee|toffees|'
    'karamell|karamellen|caramel|caramels|kola kracht|fudge|mints|'
    'pfefferminzbonbons|pepermuntjes|pastilles|halls|werthers|werther s|'
    'chewing gum|gum|kaugummi|kauwgom|kauwgum|chicle|chicles|'
    'hubba bubba|stimorol|wrigley|candy cane|zuckerstange|zuurstok|'
    'cotton candy|zuckerwatte|suikerspin|barbe a papa|algodon de azucar|'
    'jelly beans|gummy worms|sour sweets|saure schnuller|zure matten|'
    'rock candy|kandis|kandiszucker|kandij|sucre candi|dragees|dragee|'
    'mandeln gebrannt|gebrannte mandeln|cuberdons|stroopsoldaatjes|'
    'jelly babies',
  ),
  PictureWords(
    ItemGlyph('🍭', 'snacks'),
    'lollipop|lollipops|lolly|lollies|lutscher|dauerlutscher|lolli|'
    'lollis|sucette|sucettes|piruleta|piruletas|chupa chups|chupachups|'
    'chupete caramelo',
  ),
  PictureWords(
    ItemGlyph('🍿', 'snacks'),
    'popcorn|pop corn|palomitas|palomitas de maiz|pop corn sucre|'
    'microwave popcorn|mikrowellenpopcorn|chips|crisps|kartoffelchips|'
    'aardappelchips|chips de pommes de terre|patatas fritas de bolsa|'
    'patatas chips|papas fritas de bolsa|potato chips|tortilla chips|'
    'tortillachips|nachos|nacho chips|totopos|snacks|snack|knabbereien|'
    'knabbergeback|knabbelzoutjes|zoutjes|chipsletters|amuse gueules|'
    'aperitivos|aperitif snacks|flips|erdnussflips|pindarotsjes|nibbits|'
    'wokkels|pringles|lays|doritos|crunchips|funny frisch|chio|lorenz|'
    'vegetable chips|gemusechips|groentechips|veggie chips|apple chips|'
    'apfelchips|appelchips|kale chips|banana chips|bananenchips|'
    'prawn crackers|krabbenchips|kroepoek|crackers de crevettes|'
    'cortezas|chicharrones|pork scratchings|rice chips|lentil chips|'
    'linsenchips|popped chips|cheese puffs|cheetos|puffs|bugles|'
    'salzstangen snack',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍗', 'meat'),
    'chicken|hahnchen|haehnchen|hendl|huhn|huhner|poulet|kip|kippen|'
    'poulet roti|pollo|chicken breast|chicken breasts|hahnchenbrust|'
    'hahnchenbrustfilet|huhnerbrust|kipfilet|kippenborst|kippenfilet|'
    'blanc de poulet|filet de poulet|escalope de poulet|'
    'pechuga de pollo|pechugas de pollo|chicken thighs|chicken thigh|'
    'hahnchenschenkel|hahnchenkeule|hahnchenkeulen|kippendijen|'
    'kippendijfilet|cuisse de poulet|cuisses de poulet|haut de cuisse|'
    'muslo de pollo|muslos de pollo|contramuslos|drumstick|drumsticks|'
    'unterschenkel|kippenpootjes|pilons|pilons de poulet|chicken wings|'
    'wings|hahnchenflugel|chicken nuggets|nuggets|chicken strips|'
    'hahnchengeschnetzeltes|kipreepjes|kipstukjes|'
    'aiguillettes de poulet|tiras de pollo|alitas|alitas de pollo|'
    'ailes de poulet|ailes|aile de poulet|whole chicken|ganzes hahnchen|'
    'hele kip|poulet entier|pollo entero|rotisserie chicken|'
    'grillhahnchen|brathahnchen|grillkip|chicken legs|hahnchenschlegel|'
    'turkey|pute|puten|truthahn|putenbrust|putenbrustfilet|'
    'putenschnitzel|putengeschnetzeltes|putenkeule|putenhack|kalkoen|'
    'kalkoenfilet|kalkoenborst|dinde|filet de dinde|escalope de dinde|'
    'blanc de dinde|pavo|pechuga de pavo|duck|ente|enten|entenbrust|'
    'entenkeule|eend|eendenborst|eendenbout|canard|magret|'
    'magret de canard|cuisse de canard|pato|pechuga de pato|'
    'muslo de pato|goose|gans|ganse|gansebrust|gansekeule|gansbraten|'
    'oie|ganso|quail|quails|wachtel|wachteln|kwartel|caille|codorniz|'
    'poultry|geflugel|gevogelte|volaille|aves|ave|chicken liver|'
    'huhnerleber|kippenlevertjes|foies de volaille|higados de pollo|'
    'chicken hearts|huhnerherzen|chicken sausages|geflugelwurstchen|'
    'chicken schnitzel|hahnchenschnitzel|kipschnitzel|chicken burger|'
    'ground chicken|ground turkey|hahnchenhack|kipgehakt|poulet hache|'
    'pollo picado|dinde hachee|pavo picado|turkey strips|turkey steak|'
    'putensteak|kalkoenlapje|chicken drumsticks',
  ),
  PictureWords(
    ItemGlyph('🥩', 'meat'),
    'meat|fleisch|vlees|viande|carne|beef|rind|rinder|rindfleisch|'
    'rundvlees|rund|boeuf|ternera|vaca|res|steak|steaks|beefsteak|'
    'rumpsteak|ribeye|rib eye|entrecote|sirloin|sirloin steak|t bone|'
    't bone steak|tenderloin|filet mignon|rinderfilet|ossenhaas|'
    'biefstuk|filet de boeuf|solomillo|solomillo de ternera|chuleton|'
    'roast beef|roastbeef|rinderbraten|runderlappen|rosbif|asado|'
    'brisket|rinderbrust|flank steak|skirt steak|bavette|hanger steak|'
    'onglet|tafelspitz|suppenfleisch|soepvlees|pot au feu viande|'
    'carne para caldo|rinderrouladen|rouladen|roulade|rollade|'
    'blinde vinken|gulaschfleisch|goulash meat|stew meat|'
    'stoofvlees vlees|ragoutfleisch|beef cubes|beef stew|osso buco|'
    'ossobuco|beef cheeks|ochsenbacken|oxtail|ochsenschwanz|ossenstaart|'
    'queue de boeuf|rabo de toro|cola de res|pork|schwein|schweine|'
    'schweinefleisch|varken|varkens|varkensvlees|porc|cerdo|cochon|'
    'puerco|pork chops|pork chop|kotelett|koteletts|schweinekotelett|'
    'karbonade|karbonades|varkenskarbonade|cotelette|cotelettes|'
    'cote de porc|chuleta|chuletas|chuletas de cerdo|pork loin|'
    'schweinelende|lummer|varkenshaas|filet mignon de porc|lomo|'
    'lomo de cerdo|pork fillet|schweinefilet|pork tenderloin|'
    'solomillo de cerdo|pork belly|schweinebauch|buikspek|'
    'poitrine de porc|panceta|pork shoulder|schweineschulter|'
    'schweinenacken|nackensteak|nackensteaks|schweinebraten|'
    'varkensschouder|varkensnek|epaule de porc|echine|paleta de cerdo|'
    'pulled pork|pork leg|schweinekeule|schinkenbraten|pork cubes|'
    'pork medallions|medaillons|pork knuckle|eisbein|schweinshaxe|haxe|'
    'varkensschenkel|jarret de porc|codillo|pork cheeks|pork mince|'
    'schweinehack|schweinehackfleisch|varkensgehakt|porc hache|'
    'carne de cerdo picada|lamb|lamm|lammfleisch|lam|lamsvlees|agneau|'
    'cordero|lechazo|lamb chops|lammkoteletts|lamskoteletten|'
    'cotelettes d agneau|chuletas de cordero|lamb leg|lammkeule|'
    'lamsbout|gigot|gigot d agneau|pierna de cordero|lamb shoulder|'
    'lammschulter|lamsschouder|epaule d agneau|paletilla de cordero|'
    'lamb shank|lammhaxe|lamb rack|lammkarree|lamsrack|carre d agneau|'
    'lamb loin|lammrucken|lamb mince|lammhack|lamsgehakt|mutton|hammel|'
    'schaap|mouton|carnero|veal|kalb|kalbfleisch|kalbs|kalfsvlees|kalf|'
    'veau|ternera lechal|veal cutlet|kalbsschnitzel|kalfsschnitzel|'
    'escalope de veau|filete de ternera|veal shank|kalbshaxe|'
    'kalfsschenkel|jarret de veau|veal fillet|kalbsfilet|kalfsfilet|'
    'filet de veau|venison|wild|wildfleisch|hirsch|hirschfleisch|reh|'
    'rehfleisch|rehrucken|hert|hertenvlees|ree|reebout|chevreuil|cerf|'
    'venado|ciervo|corzo|wild boar|wildschwein|everzwijn|sanglier|'
    'jabali|rabbit|kaninchen|hase|konijn|haas|lapin|lievre|conejo|'
    'liebre|game|gibier|caza|horse meat|pferdefleisch|paardenvlees|'
    'cheval|carne de caballo|mince|minced meat|ground beef|ground meat|'
    'hackfleisch|hack|gehacktes|rinderhack|rinderhackfleisch|'
    'gemischtes hackfleisch|halb und halb|gehakt|rundergehakt|'
    'half om half|gehakt half om half|viande hachee|boeuf hache|'
    'steak hache|carne picada|carne molida|picada mixta|schnitzel|'
    'schnitzels|wiener schnitzel|schweineschnitzel|varkensschnitzel|'
    'escalope|escalopes|escalope panee|filete empanado|cordon bleu|'
    'cutlet|cutlets|geschnetzeltes|gyros|gyrosfleisch|doner fleisch|'
    'shawarma|kebab meat|souvlaki|cevapcici|cevapi|frikadelle|'
    'frikadellen|bulette|buletten|fleischpflanzerl|gehaktbal|'
    'gehaktballen|boulette|boulettes|albondiga|albondigas|meatball|'
    'meatballs|kottbullar|fleischballchen|hackballchen|liver|leber|'
    'rinderleber|schweineleber|kalbsleber|lever|runderlever|foie|'
    'foie de veau|higado|kidneys|nieren|niertjes|rognons|rinones|heart|'
    'herz|tongue|zunge|langue|lengua|tripe|kutteln|pens|tripes|callos|'
    'offal|innereien|orgaanvlees|abats|casqueria|beef jerky|jerky|'
    'biltong|carpaccio|tartar|tatar|tartaar|filet americain|'
    'steak tartare|pig ears|pig ear|pig feet|pig s trotters|'
    'schweinefusse|varkenspootjes|pieds de porc|manitas de cerdo|'
    'veal pate|pies de cerdo|manitas|filet|filets|fillet|fillets|filete|'
    'filetes|mett|rindermett|schweinemett|lammmett|zwiebelmett',
  ),
  PictureWords(
    ItemGlyph('🍖', 'meat'),
    'ham|hams|schinken|kochschinken|hinterschinken|rohschinken|'
    'schwarzwalder schinken|katenschinken|ham sliced|ham slices|'
    'ham hock|beenham|achterham|rauwe ham|hamlappen|jambon|jambon blanc|'
    'jambon cru|jambon de bayonne|jambon de parme|jamon|jamon serrano|'
    'jamon iberico|jamon york|jamon cocido|prosciutto|prosciutto crudo|'
    'prosciutto cotto|parma ham|parmaschinken|serrano ham|'
    'serranoschinken|serranoham|iberico|bresaola|coppa|lomo embuchado|'
    'cecina|salami|salamis|salame|salami sticks|salamini|mortadella|'
    'mortadela|pepperoni|pastrami|corned beef|kassler|kasseler|'
    'leberkase|fleischkase|meatloaf|meat loaf|hackbraten|gehaktbrood|'
    'pain de viande|pastel de carne|cold cuts|aufschnitt|'
    'wurstaufschnitt|lyoner|fleischwurst aufschnitt|beleg|vleeswaren|'
    'broodbeleg vlees|charcuterie|embutidos|embutido|fiambre|fiambres|'
    'cooked meats|deli meats|sliced meat|sandwich meat|ribs|spare ribs|'
    'spareribs|rippchen|schalrippchen|krustchen|krustenbraten|'
    'spareribs varken|travers|travers de porc|costillas|'
    'costillas de cerdo|costillas de cordero|cotes de porc|'
    'cotes d agneau|cotes de boeuf|beef ribs|pork ribs|lamb ribs|'
    'rack of ribs|leg of ham|gammon|saucisson|saucisson sec|rosette|'
    'rillettes|chorizo slices|fuet|longaniza|sobrasada|lomo curado|'
    'coppa di parma|speck tirolese|bundnerfleisch|landrauchschinken|'
    'schinkenwurfel|ham cubes|hamblokjes|des de jambon|'
    'taquitos de jamon|leberwurst aufschnitt|presskopf|sulze|'
    'zungenwurst|schwartenmagen|terrine|terrines|leberpastete|'
    'liver pate|leverpastei|pate de foie|pate de campagne|foie gras|'
    'mousse de foie|fleischsalat aufschnitt|bologna',
  ),
  PictureWords(
    ItemGlyph('🥓', 'meat'),
    'bacon|speck|bauchspeck|fruhstucksspeck|schinkenspeck|'
    'durchwachsener speck|speckwurfel|spek|ontbijtspek|spekreepjes|'
    'spekblokjes|lard|lardons|lardon|poitrine fumee|tocino|beicon|'
    'bacon bits|pancetta|guanciale|lardo|bacon slices|streaky bacon|'
    'back bacon|smoked bacon|bacon cubes|panceta ahumada|tocineta|'
    'schmalz|griebenschmalz|reuzel|saindoux|manteca de cerdo',
  ),
  PictureWords(
    ItemGlyph('🌭', 'meat'),
    'sausage|sausages|wurst|wurste|wurstchen|bratwurst|bratwurste|'
    'rostbratwurst|rostbratwurste|nurnberger|thuringer|bockwurst|'
    'weisswurst|weisswurste|knackwurst|wiener|wiener wurstchen|'
    'frankfurter|frankfurter wurstchen|currywurst|grillwurst|'
    'grillwurstchen|fleischwurst|leberwurst|blutwurst|mettwurst|'
    'teewurst|landjager|cabanossi|kabanos|kabanossi|cervelat|'
    'zervelatwurst|regensburger|debreziner|krakauer|krainer|kasekrainer|'
    'metworst|rookworst|braadworst|knakworst|knakworstjes|worst|worstje|'
    'worstjes|saucijs|saucijzen|saucijzenbroodje|boterhamworst|'
    'leverworst|grillworst|saucisse|saucisses|saucisse de toulouse|'
    'saucisse de strasbourg|knacks|chipolata|chipolatas|merguez|'
    'andouillette|boudin|boudin noir|boudin blanc|salchicha|salchichas|'
    'salchichon|salchichas frankfurt|morcilla|butifarra|chorizo|'
    'chorizos|txistorra|chistorra|hot dog|hot dogs|hotdog|hotdogs|'
    'cocktail sausages|cocktailwurstchen|mini wurstchen|'
    'cocktailworstjes|veggie sausages|vegetarische wurstchen|'
    'vegetarische worstjes|lamb sausage|merguez lamb|geflugelwurst|'
    'geflugelwiener|kalbsbratwurst|kalbswurst|nurnberger rostbratwurst|'
    'sausage meat|brat|bratwurstbrat|chair a saucisse|'
    'carne de salchicha|sausage rolls',
  ),
  PictureWords(
    ItemGlyph('🍔', 'meat'),
    'burger|burgers|hamburger|hamburgers|cheeseburger|cheeseburgers|'
    'burger patties|burger patty|patty|patties|hamburgerfleisch|'
    'hamburgerpatty|hamburgerpatties|hamburgers vlees|'
    'steak hache burger|hamburguesa|hamburguesas|veggie burger|'
    'veggie burgers|vegetarische burger|gemuseburger|beyond burger|'
    'smash burger|burger steak|chickenburger|fischburger|fish burger',
  ),
  PictureWords(
    ItemGlyph('🐟', 'fish'),
    'fish|fisch|fische|vis|poisson|poissons|pescado|pescados|pez|'
    'seafood|meeresfruchte|zeevruchten|fruits de mer|mariscos|'
    'fish fillet|fish fillets|fischfilet|fischfilets|visfilet|visfilets|'
    'filet de poisson|filete de pescado|salmon|lachs|lachsfilet|'
    'lachsfilets|zalm|zalmfilet|saumon|filet de saumon|salmon ahumado|'
    'smoked salmon|raucherlachs|gerookte zalm|saumon fume|graved lachs|'
    'gravlax|salmon fillet|salmon fillets|tuna|thunfisch|tonijn|thon|'
    'atun|bonito|tuna steak|thunfischsteak|tonijnsteak|cod|kabeljau|'
    'kabeljauw|cabillaud|morue|bacalao|skrei|dorsch|stockfisch|'
    'klippfisch|pollock|alaska pollock|alaska seelachs|seelachs|koolvis|'
    'lieu|lieu noir|abadejo|carbonero|saithe|coalfish|haddock|'
    'schellfisch|schelvis|eglefin|aiglefin|eglefino|hake|seehecht|heek|'
    'merlu|merluza|pescadilla|whiting|wittling|wijting|merlan|plaice|'
    'scholle|schol|plie|carrelet|platija|sole|seezunge|tong|tongfilet|'
    'zeetong|limande|lenguado|flounder|flunder|bot|flet|halibut|'
    'heilbutt|heilbot|fletan|turbot|steinbutt|tarbot|rodaballo|sea bass|'
    'seabass|wolfsbarsch|loup de mer|zeebaars|bar|lubina|robalo|'
    'sea bream|seabream|dorade|goldbrasse|dorade royale|zeebrasem|'
    'daurade|dorada|besugo|gilt head bream|gilthead bream|red mullet|'
    'rotbarbe|rouget|salmonete|mullet|meerasche|mulet|mackerel|makrele|'
    'makrelen|makreel|maquereau|maquereaux|caballa|verdel|trout|forelle|'
    'forellen|forel|truite|trucha|regenbogenforelle|rainbow trout|'
    'lachsforelle|zalmforel|truite saumonee|arctic char|saibling|'
    'seesaibling|bachsaibling|omble chevalier|herring|herrings|hering|'
    'heringe|heringsfilet|haring|harengs|hareng|arenque|arenques|matjes|'
    'matjesfilet|matjeshering|maatjes|maatjesharing|nieuwe haring|'
    'bismarckhering|bismarck hering|rollmops|rolmops|brathering|'
    'gabelbissen|kipper|kippers|buckling|bokking|hareng fume|sprats|'
    'sprotten|sprot|sprat|sprattus|brisling|sardine|sardines|sardinen|'
    'sardine in ol|sardientjes|sardines a l huile|sardinas|'
    'sardinas en aceite|anchovy|anchovies|sardellen|anchovis|ansjovis|'
    'anchois|anchoas|boquerones|anchovy fillets|carp|karpfen|karper|'
    'carpe|carpa|pike|hecht|snoek|brochet|lucio|pike perch|zander|'
    'snoekbaars|sandre|lucioperca|perch|barsch|flussbarsch|baars|perche|'
    'perca|ocean perch|rotbarsch|roodbaars|sebaste|gallineta|catfish|'
    'wels|waller|meerval|silure|siluro|pangasius|tilapia|swordfish|'
    'schwertfisch|zwaardvis|espadon|pez espada|monkfish|seeteufel|'
    'zeeduivel|lotte|rape|leng|lingue|maruca|eel|aal|paling|anguille|'
    'anguila|smoked eel|raucheraal|gerookte paling|conger|conger eel|'
    'meeraal|zeepaling|congre|congrio|mahi mahi|dorado|snapper|'
    'red snapper|grouper|zackenbarsch|tandbaars|merou|mero|skate|rochen|'
    'rog|raie|raya|john dory|petersfisch|zonnevis|saint pierre|'
    'pez de san pedro|char|whitefish|felchen|renke|marane|fish sticks|'
    'fish fingers|fischstabchen|vissticks|batonnets de poisson|'
    'palitos de pescado|varitas de pescado|fish cakes|fischfrikadellen|'
    'fischbuletten|viskoekjes|galettes de poisson|fish burger patties|'
    'kibbeling|lekkerbekje|backfisch|fish and chips|tuna can|'
    'thunfisch in dose|thunfischdose|tonijn in blik|thon en boite|'
    'atun en lata|caviar|kaviar|kaviaar|roe|rogen|fischrogen|kuit|'
    'viskuit|oeufs de poisson|huevas|huevas de pescado|lachskaviar|'
    'forellenkaviar|surimi|crab sticks|krebsfleisch|tuna in oil|'
    'thunfisch in ol|smoked fish|raucherfisch|gerookte vis|poisson fume|'
    'pescado ahumado|stockfish|bacalhau|snake mackerel|tarpon|'
    'grass bass|striped bass|wolffish|steinbeisser|zeewolf|loup|'
    'pescado blanco|white fish|weissfisch|rotzunge|limande sole|'
    'oeufs de morue|oeufs de lump|oeufs de saumon|oeufs de truite|'
    'chien de mer|lump roe|lumpfish roe|sardelle|sprotte|meerbrasse|'
    'brasse|seewolf|steinhai|kohler|kaviarsatz|olsardinen|olsardine',
  ),
  PictureWords(
    ItemGlyph('🦐', 'fish'),
    'shrimp|shrimps|prawn|prawns|king prawns|tiger prawns|garnele|'
    'garnelen|riesengarnelen|crevette|crevettes|crevettes roses|gambas|'
    'gamba|langostino|langostinos|camaron|camarones|garnalen|garnaal|'
    'grijze garnalen|hollandse garnalen|noordzeegarnalen|'
    'cocktail shrimps|cocktailgarnelen|nordseekrabben|krabben|'
    'krabbenfleisch|scampi|langoustine|langoustines|kaisergranat|cigala|'
    'cigalas|crayfish|flusskrebse|flusskrebs|rivierkreeft|ecrevisse|'
    'ecrevisses|cangrejo de rio|shrimp tails|shrimp cocktail|'
    'krabbencocktail|garnalencocktail|colas de camaron|colas de gamba|'
    'colas de gambas|colas de langostino|colas de langostinos',
  ),
  PictureWords(
    ItemGlyph('🦀', 'fish'),
    'crab|crabs|krabbe|taschenkrebs|krebs|krab|krabben fleisch|crabe|'
    'crabes|tourteau|araignee de mer|cangrejo|cangrejos|centollo|'
    'buey de mar|king crab|konigskrabbe|snow crab|crab meat|krabfleisch|'
    'chair de crabe|carne de cangrejo|soft shell crab',
  ),
  PictureWords(
    ItemGlyph('🦞', 'fish'),
    'lobster|lobsters|hummer|languste|langusten|kreeft|kreeften|homard|'
    'homards|langouste|langoustes|langosta|langostas|bogavante|'
    'bogavantes|spiny lobster|rock lobster|lobster tails|hummerschwanze|'
    'lobster bisque base',
  ),
  PictureWords(
    ItemGlyph('🦑', 'fish'),
    'squid|squids|calamari|calamares|calamar|kalmar|kalmare|tintenfisch|'
    'tintenfischringe|inktvis|inktvisringen|pijlinktvis|calamars|'
    'encornet|encornets|seiche|sepia|sepias|cuttlefish|chipirones|'
    'chipiron|puntillitas|calamari rings|squid rings|'
    'calamares a la romana',
  ),
  PictureWords(
    ItemGlyph('🐙', 'fish'),
    'octopus|oktopus|krake|kraken|octopussen|poulpe|pieuvre|pulpo|'
    'pulpos|baby octopus|pulpitos',
  ),
  PictureWords(
    ItemGlyph('🦪', 'fish'),
    'oyster|oysters|auster|austern|oester|oesters|huitre|huitres|ostra|'
    'ostras|mussel|mussels|miesmuscheln|muscheln|muschel|mosselen|'
    'mossel|moules|moule|mejillon|mejillones|clam|clams|venusmuscheln|'
    'vongole|venusschelpen|kokkels|palourdes|praires|almejas|almeja|'
    'chirlas|berberechos|cockles|herzmuscheln|scallop|scallops|'
    'jakobsmuscheln|jakobsmuschel|coquilles saint jacques|'
    'coquille saint jacques|saint jacques|sint jakobsschelpen|vieiras|'
    'vieira|zamburinas|razor clams|navajas|scheermessen|couteaux|'
    'sea urchin|seeigel|zee egel|oursin|erizo de mar|whelks|wulken|'
    'bulots|abalone|ormeau|oreja de mar',
  ),
  PictureWords(
    ItemGlyph('🍣', 'international'),
    'sushi|maki|nigiri|sashimi|uramaki|california roll|temaki|nori|'
    'nori sheets|norisheets|noriblatter|nori vellen|feuilles de nori|'
    'algas nori|wasabi|sushi ginger|gari|eingelegter ingwer|'
    'ingelegde gember|gingembre marine|jengibre encurtido',
  ),
  PictureWords(
    ItemGlyph('🍥', 'fish'),
    'kamaboko|narutomaki|fish cake|fischkuchen',
  ),
  PictureWords(
    ItemGlyph('🌮', 'international'),
    'taco|tacos|taco shells|tacoschalen|tacoschelpen|coquilles a tacos|'
    'tortillas para tacos|tostada|tostadas mexicanas|salsa mexicana|'
    'pico de gallo|tex mex|taco kit|taco kruiden kit|taco dinner kit|'
    'enchilada|enchiladas|nachos con queso',
  ),
  PictureWords(
    ItemGlyph('🫔', 'international'),
    'tamale|tamales|tamal|tamales precocidos|pre cooked tamale|'
    'tamale dough',
  ),
  PictureWords(
    ItemGlyph('🌯', 'international'),
    'burrito|burritos|fajita|fajitas|fajita kit|wrap kit|durum|'
    'durum doner|chimichanga|chimichangas',
  ),
  PictureWords(
    ItemGlyph('🥙', 'international'),
    'kebab|kebabs|kebap|doner|doner kebab|donerkebab|gyros pita|'
    'gyros im fladenbrot|shawarma wrap|souvlaki pita|pita gyros|'
    'falafel wrap|stuffed pita',
  ),
  PictureWords(
    ItemGlyph('🧆', 'international'),
    'falafel|falafels|falafelballchen|falafelballetjes|'
    'boulettes de falafel|bolitas de falafel|kofta|kofte|croquetas|'
    'croquetas de jamon|bitterballen|kroket|kroketten|frikandel|'
    'frikandellen|arancini',
  ),
  PictureWords(
    ItemGlyph('🥟', 'international'),
    'dumpling|dumplings|gyoza|gyozas|jiaozi|wonton|wontons|'
    'wonton wrappers|dim sum|dimsum|baozi|bao|pierogi|pirogi|piroggen|'
    'pelmeni|maultasche|maultaschen|knodel|knoedel|klosse|kloss|'
    'semmelknodel|serviettenknodel|germknodel|empanada|empanadas|'
    'empanadillas|samosa|samosas|spring rolls|fruhlingsrollen|loempia|'
    'loempias|nems|rollitos de primavera|egg rolls|pasty|pasties|'
    'calzone|momos|xiaolongbao',
  ),
  PictureWords(
    ItemGlyph('🍛', 'international'),
    'curry|curries|curry dish|currygericht|kerrie|kari|korma|'
    'tikka masala|chicken tikka masala|butter chicken|vindaloo|madras|'
    'jalfrezi|rogan josh|massaman|massaman curry|green curry|red curry|'
    'thai curry|dal|dhal|daal|dal makhani|biryani|biriyani|nasi goreng|'
    'bami goreng|bami|nasi|rendang|katsu curry|japanese curry|'
    'curry roux|curry blocks|masala|tandoori|tandoori paste|'
    'chana masala|palak paneer|aloo gobi|korma paste|tikka paste',
  ),
  PictureWords(
    ItemGlyph('🥘', 'international'),
    'paella|paellas|paella mix|shakshuka|tajine|tagine|tajin|pisto|'
    'pisto manchego|risotto dish|jambalaya|gumbo|stir fry|'
    'pfannengericht|pfanne|roerbakgerecht|poelee|salteado|wok dish|'
    'wokgericht|stoofschotel|ovenschotel|casserole|auflauf|gratin|'
    'lasagne fertig|ready meal|fertiggericht|kant en klaar maaltijd|'
    'plat cuisine|plato preparado|plato precocinado|tiefkuhlgericht|'
    'cazuela|cazuelas',
  ),
  PictureWords(
    ItemGlyph('🫕', 'international'),
    'fondue|fondues|kasefondue|kaasfondue|fondue savoyarde|'
    'fondue de queso|cheese fondue|fondue chinoise|fleischfondue|'
    'raclette dinner|gourmetten|gourmetvlees',
  ),
  PictureWords(
    ItemGlyph('🍱', 'international'),
    'bento|bento box|lunchbox meal',
  ),
  PictureWords(
    ItemGlyph('🥢', 'international'),
    'soy sauce|sojasauce|sojasosse|sojasaus|ketjap|ketjap manis|'
    'kecap manis|sauce soja|sauce soja sucree|salsa de soja|shoyu|'
    'tamari|tofu|tofus|tofu nature|silken tofu|seidentofu|zijden tofu|'
    'tofu soyeux|tofu sedoso|smoked tofu|rauchertofu|gerookte tofu|'
    'tempeh|seitan|miso|miso paste|misopaste|misopasta|pate de miso|'
    'pasta de miso|mirin|rice vinegar|reisessig|rijstazijn|'
    'vinaigre de riz|vinagre de arroz|sesame oil|sesamol|sesamolie|'
    'huile de sesame|aceite de sesamo|toasted sesame oil|'
    'dark sesame oil|light sesame oil|sriracha mayo|kimchi asiatisch|'
    'wakame|wakame seaweed|kombu|kombu seaweed|seaweed|algen|zeewier|'
    'algues|algas|dashi stock|bonito flakes|katsuobushi|furikake|'
    'panko breadcrumbs|chopsticks|essstabchen|eetstokjes|'
    'baguettes chinoises|palillos chinos|edamame snack|umeboshi|'
    'umeboshi paste|shiso leaves|tapioca|tapioca starch|tapiokastarke|'
    'tapiocameel|tapioca flour|kecap|sambal badjak|sate saus|'
    'pindasaus kant en klaar|atjar|seroendeng|kroepoek atjar|rice paper|'
    'reispapier|rijstpapier|galettes de riz vietnamiennes|'
    'papel de arroz',
  ),
  PictureWords(
    ItemGlyph('☕', 'beverages'),
    'coffee|kaffee|koffie|cafe|cafes|espresso|espressos|ristretto|lungo|'
    'cappuccino|cappuccinos|latte|latte macchiato|caffe latte|'
    'cafe latte|flat white|americano|cafe au lait|cafe con leche|'
    'cortado|macchiato|mocha|mokka|filterkaffee|filterkoffie|'
    'cafe filtre|cafe de filtro|coffee beans|kaffeebohnen|koffiebonen|'
    'cafe en grains|cafe en grano|ground coffee|gemahlener kaffee|'
    'gemalen koffie|cafe moulu|cafe molido|instant coffee|'
    'loslicher kaffee|instantkaffee|oploskoffie|cafe soluble|'
    'cafe instantaneo|nescafe|coffee pods|coffee capsules|kaffeekapseln|'
    'kaffeepads|koffiepads|koffiecups|capsules de cafe|dosettes|'
    'capsulas de cafe|nespresso|dolce gusto|senseo|tassimo|decaf|'
    'decaf coffee|entkoffeinierter kaffee|cafeinevrije koffie|'
    'cafe decafeine|cafe descafeinado|iced coffee|eiskaffee|ijskoffie|'
    'cafe glace|cafe frio|cold brew|coffee filters|kaffeefilter|'
    'koffiefilters|filtres a cafe|filtros de cafe|malzkaffee|caro|'
    'chicory coffee|zichorienkaffee|cichorei|chicoree cafe|'
    'coffee machine|kaffeemaschine|koffiezetapparaat|cafetiere|cafetera|'
    'french press|moka pot|espressokocher|coffee grinder|kaffeemuhle|'
    'koffiemolen|moulin a cafe|molinillo de cafe|coffee cup|kaffeetasse|'
    'koffiekopje|tasse a cafe|taza de cafe|mug|mugs|tasse|tassen|mok|'
    'mokken|taza|tazas|grains de cafe|granos de cafe|capuchino|'
    'capuccino',
  ),
  PictureWords(
    ItemGlyph('🍵', 'beverages'),
    'tea|teas|tee|tees|teebeutel|thee|theezakjes|sachets de the|'
    'infusion|infusions|krautertee|kruidenthee|tisane|tisanes|'
    'infusion de hierbas|herbal tea|green tea|gruner tee|groene thee|'
    'the vert|te verde|black tea|schwarztee|schwarzer tee|zwarte thee|'
    'the noir|te negro|earl grey|english breakfast|darjeeling|assam|'
    'ceylon|rooibos|rooibostee|rooibos thee|peppermint tea|'
    'pfefferminztee|pfefferminz tee|minztee|muntthee|verse muntthee|'
    'the a la menthe|menthe poivree tisane|poleo menta|chamomile|'
    'chamomile tea|kamille|kamillentee|kamillethee|camomille|manzanilla|'
    'fruit tea|fruchtetee|fruchttee|vruchtenthee|the aux fruits|'
    'infusion de frutas|ginger tea|ingwertee|gemberthee|fennel tea|'
    'fencheltee|venkelthee|sage tea|salbeitee|hibiscus|hibiskustee|'
    'hagebuttentee|rosehip tea|lemon tea|zitronentee|matcha|'
    'matcha powder|matchapulver|chai|chai latte|chai tea|masala chai|'
    'oolong|jasmine tea|jasmintee|jasmijnthee|white tea|weisser tee|'
    'loose tea|loser tee|losse thee|the en vrac|te a granel|tea bags|'
    'kombucha|kombuchas|yogi tea|pukka|teekanne beutel|pickwick|lipton|'
    'twinings|teaset|thee set|zimttee|kindertee',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🫖', 'beverages'),
    'teapot|teapots|teekanne|teekannen|theepot|theepotten|theiere|'
    'theieres|tetera|teteras|kettle|kettles|wasserkocher|waterkoker|'
    'waterkokers|bouilloire|hervidor|hervidor de agua|electric kettle|'
    'tea kettle|samovar',
  ),
  PictureWords(
    ItemGlyph('🧉', 'beverages'),
    'mate|yerba mate|yerba|mate tea|matetee|mate thee|the mate|'
    'club mate|chimarrao|mate tee',
  ),
  PictureWords(
    ItemGlyph('🧋', 'beverages'),
    'bubble tea|boba|boba tea|bubble tea pearls|tapioca pearls|'
    'tapiokaperlen|tapiocaparels|perles de tapioca|perlas de tapioca|'
    'milk tea|milchtee',
  ),
  PictureWords(
    ItemGlyph('🧃', 'beverages'),
    'juice|juices|saft|safte|fruchtsaft|fruchtsafte|sap|sappen|'
    'vruchtensap|jus|jus de fruits|zumo|zumos|jugo|jugos|zumo de frutas|'
    'nectar|nectars|nektar|nectar de fruits|nectar de frutas|'
    'orange juice|orangensaft|o saft|sinaasappelsap|jus d orange|'
    'zumo de naranja|jugo de naranja|apple juice|apfelsaft|appelsap|'
    'jus de pomme|zumo de manzana|jugo de manzana|apfelschorle|schorle|'
    'saftschorle|appelspritzer|multivitamin juice|multivitaminsaft|'
    'multivitaminensap|jus multivitamine|zumo multivitaminas|'
    'grape juice|traubensaft|druivensap|jus de raisin|zumo de uva|'
    'cranberry juice|cranberrysaft|tomato juice|tomatensaft|tomatensap|'
    'jus de tomate|zumo de tomate|vegetable juice|gemusesaft|groentesap|'
    'carrot juice|karottensaft|mohrensaft|wortelsap|lemon juice|'
    'zitronensaft|citroensap|jus de citron|zumo de limon|lime juice|'
    'limettensaft|limoensap|jus de citron vert|zumo de lima|'
    'pineapple juice|ananassaft|ananassap|jus d ananas|zumo de pina|'
    'grapefruit juice|grapefruitsaft|pampelmusensaft|grapefruitsap|'
    'jus de pamplemousse|zumo de pomelo|smoothie|smoothies|innocent|'
    'capri sun|caprisun|juice box|trinkpacker|pakjes drinken|'
    'brique de jus|brick de zumo|sirupgetrank|fruchtsaftgetrank|'
    'fruit drink|vruchtendrank|boisson aux fruits|bebida de frutas|'
    'ice tea juice|ace juice|ace saft|blutorangensaft|birnensaft|'
    'perensap|kirschsaft|kersensap|rhabarbersaft|rhubarb nectar|'
    'rhabarbernektar|lychee nectar|passion fruit nectar|maracujasaft|'
    'maracujanektar|mango nectar|mangonektar|mangosap|fruit nectar|'
    'fruchtnektar|vruchtennectar|bananensaft|banannektar|holundersaft|'
    'vliersap|aloe vera drink|sea buckthorn juice|sanddornsaft|'
    'fruit punch|fruchtpunsch',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🥤', 'beverages'),
    'soda|sodas|soft drink|soft drinks|softdrink|softdrinks|frisdrank|'
    'frisdranken|boisson gazeuse|boissons gazeuses|refresco|refrescos|'
    'gaseosa|gaseosas|cola|colas|coke|coca cola|cocacola|cola zero|'
    'coke zero|diet coke|pepsi|pepsi max|fanta|sprite|seven up|'
    'schweppes|mezzo mix|spezi|fritz kola|afri cola|lemonade|lemonades|'
    'limonade|limonaden|limo|limonada|limonadas|gaseosa de limon|'
    'ginger ale|ginger beer|tonic|tonic water|bitter lemon|root beer|'
    'dr pepper|mountain dew|energy drink|energy drinks|energydrink|'
    'energydrinks|energiedrank|boisson energisante|bebida energetica|'
    'red bull|monster|monster energy|rockstar|club soda|iced tea|'
    'ice tea|icetea|eistee|ijsthee|the glace|the glace peche|te helado|'
    'te frio|fuze tea|lipton ice tea|nestea|arizona|fassbrause|malzbier|'
    'malt drink|caramel malt drink|vitamalz|karamalz|sportgetrank|'
    'sports drink|sportdrank|boisson isotonique|bebida isotonica|'
    'isotonic drink|gatorade|powerade|aquarius|isostar|fruit soda|'
    'orange soda|orangenlimonade|sinas|soda a l orange|'
    'gaseosa de naranja|lemon soda|zitronenlimonade|cream soda|'
    'milkshake drink|slushie|slush|slush ice|granizado|kombucha soda|'
    'non alcoholic cocktail|alkoholfreier cocktail|mocktail|mocktails|'
    'shake|shakes|protein shake|eiweissshake|eiwitshake|'
    'batido de proteinas|eau tonique|agua tonica|tonica|tea glace|'
    'tea glacee|tea glace peche|tea frio|tea helado',
    form: true,
  ),
  PictureWords(
    ItemGlyph('💧', 'beverages'),
    'water|wasser|water fles|eau|eaux|agua|aguas|mineral water|'
    'mineralwasser|mineraalwater|eau minerale|agua mineral|'
    'sparkling water|sprudelwasser|sprudel|selters|selterswasser|'
    'bruiswater|spa rood|eau gazeuse|eau petillante|agua con gas|'
    'still water|stilles wasser|plat water|spa blauw|eau plate|'
    'agua sin gas|spa|tafelwasser|tafelwater|flavoured water|'
    'wasser mit geschmack|water met smaak|eau aromatisee|agua con sabor|'
    'bottled water|flaschenwasser|flessenwater|eau en bouteille|'
    'agua embotellada|gerolsteiner|volvic|evian|vittel|perrier|'
    'san pellegrino|chaudfontaine|bar le duc|font vella|lanjaron|vichy|'
    'vichy catalan|soda water|sodawasser|spuitwater|coconut water drink|'
    'distilled water|destilliertes wasser|gedestilleerd water|'
    'eau distillee|agua destilada|water filter|wasserfilter|waterfilter|'
    'brita',
  ),
  PictureWords(
    ItemGlyph('🍺', 'beverages'),
    'beer|beers|bier|biere|bieren|bieres|cerveza|cervezas|birra|lager|'
    'lagers|pils|pilsner|pilsener|pils bier|bock|bockbier|doppelbock|'
    'weissbier|weizen|weizenbier|hefeweizen|hefeweizenbier|witbier|'
    'blanche|biere blanche|cerveza de trigo|ale|pale ale|india pale ale|'
    'ipa|stout|stouts|porter|kolsch|altbier|marzen|lambic|kriek|gueuze|'
    'tripel|dubbel|saison|craft beer|craftbier|speciaalbier|'
    'biere artisanale|cerveza artesanal|alcohol free beer|'
    'non alcoholic beer|alkoholfreies bier|alcoholvrij bier|'
    'biere sans alcool|cerveza sin alcohol|radler|radlers|alster|'
    'alsterwasser|shandy|panache|clara|cider|ciders|cidre|sidra|'
    'apfelwein|ebbelwoi|appelcider|perry|birnenwein|becks|heineken|'
    'grolsch|amstel|jupiler|hertog jan|bavaria|krombacher|warsteiner|'
    'bitburger|paulaner|erdinger|franziskaner|augustiner|astra|'
    'budweiser|estrella|estrella damm|mahou|san miguel|kronenbourg|'
    'leffe|duvel|chimay|guinness|carlsberg|tuborg|stella|stella artois|'
    'desperados|bierkasten|bierkrat|kratje bier|six pack beer|'
    'beer crate|sake beer|weissbierglas|bierglas|beer glasses|'
    'kasten bier|berliner weisse',
  ),
  PictureWords(
    ItemGlyph('🍷', 'beverages'),
    'wine|wines|wein|weine|wijn|wijnen|vin|vins|vino|vinos|red wine|'
    'rotwein|rode wijn|vin rouge|vino tinto|tinto|white wine|weisswein|'
    'witte wijn|vin blanc|vino blanco|rose wine|rosewein|rose wijn|'
    'vin rose|vino rosado|rosado|dry white wine|cooking wine|kochwein|'
    'kookwijn|vin de cuisine|vino para cocinar|merlot|cabernet|'
    'cabernet sauvignon|pinot noir|pinot grigio|pinot gris|'
    'sauvignon blanc|chardonnay|riesling|grauburgunder|weissburgunder|'
    'spatburgunder|dornfelder|silvaner|muller thurgau|gruner veltliner|'
    'chianti|rioja|tempranillo|garnacha|primitivo|montepulciano|'
    'bordeaux|bourgogne|beaujolais|cotes du rhone|chablis|sancerre|'
    'muscadet|malbec|shiraz|syrah|zinfandel|lambrusco|albarino|verdejo|'
    'vinho verde|port|portwein|port wine|porto|oporto|sherry|jerez|fino|'
    'manzanilla jerez|madeira|marsala|vermouth|wermut|vermout|'
    'martini bianco|martini rosso|vermut|sangria|sangrias|'
    'tinto de verano|mulled wine|gluhwein|bisschopswijn|vin chaud|'
    'vino caliente|weinschorle|spritzer|wine spritzer|gespritzter|'
    'fruit wine|obstwein|vruchtenwijn|wine box|bag in box|weinkarton|'
    'weinflasche|wijnfles|wine bottle|dessert wine|dessertwein|'
    'dessertwijn|vin doux|vino dulce|eiswein|ice wine|sake wine|'
    'rice wine|reiswein|rijstwijn|vin de riz|vino de arroz',
  ),
  PictureWords(
    ItemGlyph('🍾', 'beverages'),
    'champagne|champagner|champan|sparkling wine|sekt|sekte|schaumwein|'
    'mousserende wijn|vin mousseux|mousseux|vino espumoso|espumoso|'
    'prosecco|proseccos|cava|cavas|cremant|cremant d alsace|asti|'
    'asti spumante|spumante|franciacorta|lambrusco frizzante|frizzante|'
    'perlwein|parelwijn|petillant|vino de aguja|cider brut|kindersekt|'
    'alkoholfreier sekt|alcoholvrije bubbels|champagne sans alcool|'
    'cremant de loire|moet|veuve clicquot|freixenet|rotkappchen|mumm|'
    'henkell|faber',
  ),
  PictureWords(
    ItemGlyph('🍶', 'beverages'),
    'sake|nihonshu|soju|shochu|makgeolli|umeshu|plum wine|pflaumenwein|'
    'pruimenwijn|vin de prune|vino de ciruela|mirin rice wine|'
    'cooking sake|kochsake',
  ),
  PictureWords(
    ItemGlyph('🥃', 'beverages'),
    'whisky|whiskey|whiskies|whiskeys|scotch|scotch whisky|single malt|'
    'bourbon|bourbon whiskey|rye whiskey|irish whiskey|jack daniels|'
    'jack daniel s|jameson|johnnie walker|vodka|vodkas|wodka|wodkas|'
    'absolut|smirnoff|gin|gins|genever|jenever|jonge jenever|'
    'oude jenever|gordon s|bombay sapphire|hendrick s|tanqueray|rum|'
    'rums|rhum|rhum blanc|rhum brun|ron|rones|bacardi|havana club|'
    'captain morgan|cachaca|pitu|tequila|tequilas|mezcal|cognac|cognacs|'
    'armagnac|brandy|brandies|weinbrand|asbach|brandewijn|vieux|conac|'
    'calvados|grappa|grappas|ouzo|raki|rak|arak|arrak|pastis|ricard|'
    'pernod|absinthe|absinth|absenta|sambuca|anisette|anis del mono|'
    'aquavit|akvavit|korn|doppelkorn|schnaps|schnapse|obstler|obstbrand|'
    'kirschwasser|kirsch schnaps|williams birnenbrand|williams|'
    'zwetschgenwasser|slivovitz|sliwowitz|himbeergeist|enzian|klare|'
    'korenwijn|eau de vie|eaux de vie|aguardiente|orujo|pisco|liqueur|'
    'liqueurs|likor|likore|likeur|likeuren|licor|licores|liquor|liquors|'
    'spirits|spirituosen|sterke drank|sterkedrank|spiritueux|'
    'licores fuertes|eierlikor|eggnog liqueur|advocaat|advokaat|'
    'amaretto|amarettos|limoncello|baileys|bailey s|kahlua|tia maria|'
    'jagermeister|jager|krauterlikor|herbal liqueur|krauterschnaps|'
    'underberg|unicum|fernet|fernet branca|averna|ramazzotti|campari|'
    'aperol|cointreau|triple sec|grand marnier|curacao|blue curacao|'
    'malibu|southern comfort|drambuie|frangelico|disaronno|'
    'licor de cafe|coffee liqueur|kaffeelikor|koffielikeur|'
    'liqueur de cafe|creme de cassis|cassis likor|chambord|sloe gin|'
    'schlehenfeuer|ratafia|pacharan|patxaran|orujo de hierbas|'
    'ginger liqueur|walnut liqueur|nusslikor|almond liqueur|'
    'peppermint liqueur|pfefferminzlikor|berliner luft|kleiner feigling|'
    'ficken|apfelkorn|saurer apfel|feigling|mead|honey wine|honigwein|'
    'bitters|angostura|shots|schnapsglaser|shotglaasjes|spirit|schnapps|'
    'herbal bitter|krauterbitter|magenbitter|kornbrand|bierbrand',
  ),
  PictureWords(
    ItemGlyph('🍸', 'beverages'),
    'cocktail|cocktails|cocktail mix|cocktailmix|cocktail mixer|martini|'
    'martinis|cosmopolitan|margarita|margaritas|margarita mix|negroni|'
    'negronis|manhattan|gin tonic|gin and tonic|gintonic|aperol spritz|'
    'hugo|spritz|espresso martini|long island|tom collins|'
    'cocktail cherries jar|cocktailglazen|cocktail glasses|'
    'cocktailglaser|shaker|cocktail shaker',
  ),
  PictureWords(
    ItemGlyph('🍹', 'beverages'),
    'punch|punsch|bowle|bowl punch|ponche|ponche de frutas|'
    'punch alcoholic|fruit punch alcoholic|grog|grog alcoholic|'
    'feuerzangenbowle|eierpunsch|kinderpunsch|'
    'non alcoholic mulled punch|elderberry punch|mojito|mojitos|'
    'caipirinha|caipirinhas|caipiroska|daiquiri|daiquiris|pina colada|'
    'mai tai|tequila sunrise|sex on the beach|zombie|cuba libre|'
    'planters punch|swimming pool cocktail|batida|batida de coco|tiki|'
    'frozen margarita|longdrink|longdrinks|alcopop|alcopops|breezer|'
    'bacardi breezer|smirnoff ice|hooch',
  ),
  PictureWords(
    ItemGlyph('🧊', 'frozen'),
    'ice|ice cubes|ice cube|eiswurfel|crushed ice|crushed eis|'
    'ijsblokjes|ijsblokje|gemalen ijs|glacons|glace pilee|hielo|'
    'cubitos de hielo|cubitos|hielo picado|ice bag|eisbeutel|ijszak|'
    'ice pack|kuhlakku|koelelement|pain de glace|acumulador de frio|'
    'cooler|kuhlbox|koelbox|glaciere|nevera portatil',
  ),
  PictureWords(
    ItemGlyph('🍕', 'frozen'),
    'pizza|pizzas|pizze|frozen pizza|tiefkuhlpizza|tk pizza|'
    'diepvriespizza|pizza surgelee|pizza congelada|pizza margherita|'
    'margherita|salami pizza|pizza salami|pizza funghi|pizza hawaii|'
    'pizza tonno|pizzabrotchen|pizzabroodjes|mini pizzas|pizza baguette|'
    'pizzabaguette|flammkuchen pizza|pizzette|calzone pizza|pizza base|'
    'pizzaboden|pizzabodem|fond de pizza|base de pizza|wagner|'
    'dr oetker pizza|ristorante|ristorante pizza|big americans|pinsa',
  ),
  PictureWords(
    ItemGlyph('🍟', 'frozen'),
    'fries|french fries|chips frozen|oven chips|pommes frites|fritten|'
    'friet|frieten|patat|frites|frites surgelees|frites au four|'
    'patatas fritas|patatas fritas congeladas|papas fritas|'
    'papas a la francesa|curly fries|steakhouse fries|'
    'sweet potato fries|susskartoffelpommes|zoete aardappel friet|'
    'backofen pommes|ofenfrites|ovenfriet|wedges|kroketjes|'
    'croquetas de patata|aardappelkroketjes|mcain|mccain|aviko|'
    'crinkle fries|chips and fries',
  ),
  PictureWords(
    ItemGlyph('🥪', 'bakery'),
    'sandwich|sandwiches|sandwichs|sandwiche|belegtes brot|'
    'belegtes brotchen|belegte brotchen|stulle|stullen|butterbrot|'
    'butterbrote|klappstulle|broodje beleg|boterham|boterhammen|tosti|'
    'tostis|croque monsieur|croque madame|sandwich club|club sandwich|'
    'bocadillo|bocadillos|montadito|montaditos|sandwich mixto|panini|'
    'paninis|panino|bagel sandwich|sub|subs|hoagie|hoagies|toastie|'
    'toasties|triangle sandwich|sandwichs triangle|wrap sandwich|'
    'sandwich bread loaf',
  ),
  PictureWords(
    ItemGlyph('🧻', 'household'),
    'toilet paper|toilet roll|toilet rolls|loo roll|loo rolls|'
    'toilettenpapier|klopapier|wc papier|wc rolle|wc rollen|klorollen|'
    'toiletpapier|papier toilette|papier hygienique|'
    'rouleaux de papier toilette|papel higienico|papel de bano|'
    'rollos de papel higienico|moist toilet paper|'
    'feuchtes toilettenpapier|vochtig toiletpapier|'
    'papier toilette humide|papel higienico humedo|kitchen roll|'
    'kitchen rolls|kitchen paper|kitchen towel|kitchen towels|'
    'paper towel|paper towels|kuchenrolle|kuchenrollen|kuchenpapier|'
    'keukenrol|keukenrollen|keukenpapier|essuie tout|papier essuie tout|'
    'rouleau essuie tout|papel de cocina|rollo de cocina|roll de cocina|'
    'papel absorbente|tissues|tissue|facial tissues|facial tissue|'
    'taschentucher|papiertaschentucher|tempos|tempo|kleenex|'
    'kosmetiktucher|zakdoekjes|papieren zakdoekjes|tissues box|'
    'tissuedoos|mouchoirs|mouchoirs en papier|panuelos|'
    'panuelos de papel|kleenex box|napkins|paper napkins|serviette|'
    'servietten|papierservietten|servet|servetten|papieren servetten|'
    'serviettes|serviettes en papier|servilleta|servilletas|'
    'servilletas de papel|aluminium foil|aluminum foil|tin foil|foil|'
    'alufolie|aluminiumfolie|alufolie rolle|papier aluminium|papier alu|'
    'papel de aluminio|papel albal|albal|cling film|clingfilm|'
    'plastic wrap|saran wrap|frischhaltefolie|vershoudfolie|'
    'huishoudfolie|film alimentaire|film etirable|papel film|'
    'film transparente|baking paper|parchment paper|greaseproof paper|'
    'backpapier|bakpapier|papier cuisson|papier sulfurise|'
    'papel de horno|papel vegetal|papel para hornear|wax paper',
  ),
  PictureWords(
    ItemGlyph('🧼', 'personal care'),
    'soap|soaps|seife|seifen|zeep|zepen|savon|savons|jabon|jabones|'
    'hand soap|handseife|flussigseife|handzeep|vloeibare zeep|'
    'savon pour les mains|savon liquide|jabon de manos|jabon liquido|'
    'soap bar|stuckseife|bar soap|zeepblok|pain de savon|'
    'pastilla de jabon|soap refill|seifennachfuller|navulling zeep|'
    'recharge savon|recambio jabon|shower gel|shower gels|duschgel|'
    'duschgels|douchegel|douchegels|gel douche|gels douche|gel de ducha|'
    'geles de ducha|body wash|duschbad|duschcreme|douchecreme|'
    'creme de douche|crema de ducha|shower oil|duschol|doucheolie|'
    'huile de douche|aceite de ducha|intimate wash|intimwaschlotion|'
    'intieme wasgel|gel intime|gel intimo|dove|palmolive|nivea dusche|'
    'fa|axe|sanex|treaclemoon',
  ),
  PictureWords(
    ItemGlyph('🫧', 'household'),
    'dish soap|dishwashing liquid|washing up liquid|spulmittel|'
    'geschirrspulmittel|handspulmittel|afwasmiddel|'
    'vloeibaar afwasmiddel|liquide vaisselle|produit vaisselle|'
    'lavavajillas|lavavajillas a mano|detergente lavavajillas|fairy|'
    'dreft|pril|palmolive vaisselle|mir vaisselle|dishwasher tablets|'
    'dishwasher tabs|dishwasher pods|spulmaschinentabs|'
    'spulmaschinentabletten|geschirrspultabs|geschirrspultabletten|'
    'vaatwastabletten|vaatwasblokjes|vaatwascapsules|'
    'tablettes lave vaisselle|pastilles lave vaisselle|'
    'capsules lave vaisselle|pastillas lavavajillas|'
    'pastillas para lavavajillas|finish tabs|somat|sun tabs|'
    'dishwasher salt|regeneriersalz|spulmaschinensalz|vaatwaszout|'
    'sel regenerant|sel lave vaisselle|sal lavavajillas|rinse aid|'
    'klarspuler|glansspoelmiddel|liquide de rincage|abrillantador|'
    'cleaner|cleaners|cleaning|reiniger|allzweckreiniger|allesreiniger|'
    'schoonmaakmiddel|schoonmaakmiddelen|nettoyant|nettoyants|'
    'nettoyant multi usages|produit menager|produits menagers|limpiador|'
    'limpiadores|limpiador multiusos|multiusos|all purpose cleaner|'
    'multi surface cleaner|surface cleaner|kitchen cleaner|'
    'kuchenreiniger|keukenreiniger|nettoyant cuisine|'
    'limpiador de cocina|bathroom cleaner|badreiniger|badkamerreiniger|'
    'nettoyant salle de bain|limpiador de bano|glass cleaner|'
    'window cleaner|glasreiniger|fensterreiniger|ruitenreiniger|'
    'lave vitre|nettoyant vitres|limpiacristales|toilet cleaner|'
    'wc reiniger|toilettenreiniger|wc gel|wc ente|toiletreiniger|'
    'wc eend|nettoyant wc|gel wc|canard wc|limpiador wc|pato wc|'
    'floor cleaner|bodenreiniger|vloerreiniger|nettoyant sol|'
    'limpiador de suelos|friegasuelos|cif|ajax|meister proper|mr proper|'
    'mr muscle|viakal|antikal|harpic|domestos|dettol|sagrotan|'
    'disinfectant|desinfektionsmittel|desinfectiemiddel|desinfectant|'
    'desinfectante|disinfectant spray|disinfectant wipes|'
    'desinfektionstucher|desinfectiedoekjes|lingettes desinfectantes|'
    'toallitas desinfectantes|cleaning wipes|reinigungstucher|'
    'lingettes nettoyantes|toallitas limpiadoras|bleach|chlorbleiche|'
    'bleichmittel|bleek|bleekmiddel|eau de javel|javel|lejia|'
    'oxygen bleach|descaler|entkalker|ontkalker|detartrant|antical|'
    'descaling solution|limescale remover|kalkloser|kalkreiniger|'
    'kalkverwijderaar|anti calcaire|degreaser|degreaser spray|fettloser|'
    'ontvetter|degraissant|desengrasante|oven cleaner|backofenreiniger|'
    'ovenreiniger|nettoyant four|limpiahornos|drain cleaner|'
    'rohrreiniger|abflussreiniger|ontstopper|gootsteenontstopper|'
    'deboucheur|desatascador liquido|scouring powder|scheuerpulver|'
    'schuurpoeder|poudre a recurer|polvo limpiador|scouring cream|'
    'scheuermilch|schuurmiddel|creme a recurer|crema limpiadora|'
    'cleaning vinegar|essigreiniger|schoonmaakazijn|vinaigre menager|'
    'vinagre de limpieza|citric acid|zitronensaure|citroenzuur|'
    'acide citrique|acido citrico|soda crystals|soda kristalle|'
    'soda kristallen|cristaux de soude|carbonato sodico|ammonia|'
    'salmiakgeist|ammoniak|ammoniaque|amoniaco|bubble bath|schaumbad|'
    'badschaum|badeschaum|badschuim|bain moussant|gel de bano|'
    'espuma de bano|bath foam|badezusatz|badzout|bath salts|badesalz|'
    'sels de bain|sales de bano|bath bomb|bath bombs|badekugel|'
    'badekugeln|bruisbal|bombe de bain|bomba de bano|bath oil|badol|'
    'badolie|huile de bain|aceite de bano|eau oxygenee|'
    'wasserstoffperoxid|hydrogen peroxide|agua oxigenada|'
    'waterstofperoxide|sel pour lave vaisselle',
  ),
  PictureWords(
    ItemGlyph('🧴', 'personal care'),
    'shampoo|shampoos|shampooing|champu|champus|dry shampoo|'
    'trockenshampoo|droogshampoo|shampooing sec|champu seco|conditioner|'
    'conditioners|spulung|haarspulung|cremespoeling|conditioner haar|'
    'apres shampooing|apres shampoing|acondicionador|'
    'suavizante para el pelo|hair mask|haarmaske|haarmasker|'
    'masque capillaire|mascarilla capilar|hair oil|haarol|haarolie|'
    'huile capillaire|aceite capilar|leave in|hair serum|haarserum|'
    'lotion|lotions|body lotion|bodylotion|korperlotion|lait corporel|'
    'locion corporal|body milk|korpermilch|bodymilk|leche corporal|'
    'body cream|korpercreme|bodycreme|creme corporelle|crema corporal|'
    'body butter|korperbutter|hand cream|handcreme|creme pour les mains|'
    'creme mains|crema de manos|face cream|gesichtscreme|gezichtscreme|'
    'creme visage|crema facial|day cream|tagescreme|dagcreme|'
    'creme de jour|crema de dia|night cream|nachtcreme|creme de nuit|'
    'crema de noche|moisturiser|moisturizer|feuchtigkeitscreme|'
    'vochtinbrengende creme|creme hydratante|crema hidratante|eye cream|'
    'augencreme|oogcreme|creme contour des yeux|crema contorno de ojos|'
    'foot cream|fusscreme|voetcreme|creme pour les pieds|crema de pies|'
    'facial serum|serum|serums|gesichtsserum|serum visage|serum facial|'
    'facial oil|gesichtsol|gezichtsolie|huile visage|aceite facial|'
    'facial toner|toner|gesichtswasser|tonic gezicht|lotion tonique|'
    'tonico facial|facial mist|micellar water|mizellenwasser|'
    'micellair water|eau micellaire|agua micelar|makeup remover|'
    'make up remover|abschminktucher|abschminkmittel|'
    'make up remover pads|demaquillant|desmaquillante|cleansing milk|'
    'reinigungsmilch|reinigingsmelk|lait demaquillant|leche limpiadora|'
    'facial cleanser|face wash|waschgel|gesichtsreinigung|'
    'gezichtsreiniger|nettoyant visage|limpiador facial|'
    'facial cleansing foam|reinigungsschaum|face mask|gesichtsmaske|'
    'gezichtsmasker|masque visage|mascarilla facial|sheet mask|'
    'tuchmaske|sunscreen|sun cream|suncream|sun lotion|sun spray|'
    'sonnencreme|sonnenschutz|sonnenmilch|sonnenspray|sonnenschutzspray|'
    'zonnebrand|zonnebrandcreme|zonnebrandmelk|zonnespray|creme solaire|'
    'ecran solaire|lait solaire|protection solaire|protector solar|'
    'crema solar|bloqueador solar|after sun|aftersun|apres soleil|'
    'after sun lotion|self tanner|selbstbrauner|selbstbraeuner|'
    'zelfbruiner|autobronzant|autobronceador|deodorant|deodorants|deo|'
    'deos|deospray|deoroller|deostick|deodorant spray|antitranspirant|'
    'antiperspirant|anti transpirant|deodorante|desodorante|'
    'desodorantes|body spray|korperspray|bodyspray|brume corporelle|'
    'bruma corporal|toothpaste|zahnpasta|zahncreme|zahngel|tandpasta|'
    'dentifrice|pate dentifrice|pasta de dientes|pasta dentifrica|'
    'dentifrico|elmex|colgate|sensodyne|signal|aronal|mouthwash|'
    'mundwasser|mundspulung|mondwater|mondspoeling|bain de bouche|'
    'elixir bucal|enjuague bucal|listerine|lip balm|lippenpflege|'
    'lippenbalsam|labello|lippenbalsem|baume a levres|baume levres|'
    'balsamo labial|protector labial|cacao labial|lip balm stick|'
    'lip scrub|vaseline|vaselina|petroleum jelly|baby oil|babyol|'
    'babyolie|huile pour bebe|aceite para bebe|baby lotion|babylotion|'
    'baby cream|babycreme|wundschutzcreme|nappy cream|diaper cream|'
    'billencreme|creme pour le change|crema del panal|bepanthen|'
    'sudocrem|nivea|nivea creme|eucerin|cetaphil|la roche posay|'
    'vichy creme|penaten|weleda|balea|garnier|loreal|l oreal|olaz|olay|'
    'aloe vera gel|aloe gel|body oil|korperol|lichaamsolie|'
    'huile corporelle|aceite corporal|massage oil|massageol|massageolie|'
    'huile de massage|aceite de masaje|beard oil|bartol|baardolie|'
    'huile a barbe|aceite para barba|beard balm|bartbalsam|baardbalsem|'
    'aftershave|after shave|aftershave balsam|rasierwasser|'
    'after shave lotion|lotion apres rasage|'
    'locion para despues del afeitado|perfume|perfumes|parfum|parfums|'
    'eau de toilette|eau de parfum|cologne|kolnisch wasser|colonia|'
    'agua de colonia|body powder|korperpuder|talcum|talkum|talc|talco|'
    'polvos de talco|baby powder|babypuder|babypoeder|talc bebe|'
    'polvos de bebe|hair gel|haargel|gel cheveux|gel fijador|'
    'gel para el pelo|hair wax|haarwachs|haarwax|cire coiffante|'
    'cera para el pelo|hairspray|hair spray|haarspray|laque|'
    'laque cheveux|laca|laca de pelo|mousse|haarschaum|haarmousse|'
    'mousse coiffante|espuma para el pelo|hair dye|haarfarbe|haarverf|'
    'coloration|tinte|tinte de pelo|tinte para el pelo|hand sanitizer|'
    'handdesinfektion|handdesinfektionsmittel|handgel|'
    'desinfecterende handgel|gel hydroalcoolique|gel desinfectante|'
    'gel hidroalcoholico|cotton pads|wattepads|wattenschijfjes|'
    'disques de coton|discos de algodon|cotton wool|watte|watten|coton|'
    'algodon|cotton swabs|cotton buds|q tips|wattestabchen|'
    'wattenstaafjes|cotons tiges|coton tige|bastoncillos|'
    'bastoncillos de algodon|facial cleansing wipes|makeup wipes|'
    'feuchttucher gesicht|make up doekjes|lingettes demaquillantes|'
    'toallitas desmaquillantes|tampons|tampon|tampons o b|o b|tampax|'
    'sanitary pads|sanitary pad|pads|binden|damenbinden|maandverband|'
    'serviettes hygieniques|compresas|panty liners|slipeinlagen|'
    'inlegkruisjes|protege slips|salvaslips|menstrual cup|'
    'menstruationstasse|menstruatiecup|coupe menstruelle|copa menstrual|'
    'period pants|intimate care|scheiden|condoms|kondome|condooms|'
    'preservatifs|preservativos|durex|lubricant|gleitgel|glijmiddel|'
    'lubrifiant|lubricante|lait nettoyant|beurre corporel|'
    'manteca corporal|gesichtsburste|korperburste|korperpeelingburste',
  ),
  PictureWords(
    ItemGlyph('🪥', 'personal care'),
    'toothbrush|toothbrushes|zahnburste|zahnbursten|tandenborstel|'
    'tandenborstels|brosse a dents|brosses a dents|cepillo de dientes|'
    'cepillos de dientes|electric toothbrush|elektrische zahnburste|'
    'elektrische tandenborstel|brosse a dents electrique|'
    'cepillo electrico|toothbrush heads|replacement heads|'
    'aufsteckburste|aufsteckbursten|opzetborstels|opzetborstel|'
    'brossettes|cabezales|recambios cepillo|interdental brushes|'
    'interdentalbursten|ragers|tandenstokers|brossettes interdentaires|'
    'cepillos interdentales|baby toothbrush|kinderzahnburste|'
    'kindertandenborstel|soft children s toothbrush|oral b|oral b heads|'
    'philips sonicare',
  ),
  PictureWords(
    ItemGlyph('🦷', 'personal care'),
    'dental floss|floss|zahnseide|flosdraad|tandzijde|fil dentaire|'
    'hilo dental|seda dental|floss picks|zahnseidesticks|flossers|'
    'tongue scraper|zungenreiniger|tongschraper|gratte langue|'
    'limpiador lingual|denture tablets|gebissreiniger|kukident|corega|'
    'steradent|dental chews|teething gel|zahnungsgel|tandjesgel|'
    'denture cream|haftcreme|tooth whitening|whitening strips',
  ),
  PictureWords(
    ItemGlyph('🪒', 'personal care'),
    'razor|razors|rasierer|rasierapparat|nassrasierer|einwegrasierer|'
    'scheermes|scheermesjes|wegwerpscheermesjes|rasoir|rasoirs|'
    'rasoir jetable|cuchilla|cuchillas|maquinilla|maquinillas|'
    'maquinilla de afeitar|razor blades|razor blade|rasierklingen|'
    'rasierklinge|scheermesjes navul|lames de rasoir|'
    'cuchillas de afeitar|hojas de afeitar|shaving foam|rasierschaum|'
    'scheerschuim|mousse a raser|espuma de afeitar|shaving gel|'
    'rasiergel|scheergel|gel a raser|gel de afeitar|shaving cream|'
    'rasiercreme|scheercreme|creme a raser|crema de afeitar|shaving oil|'
    'rasierol|scheerolie|huile de rasage|aceite de afeitar|gillette|'
    'wilkinson|venus razor|epilator|epilierer|epilateur|depiladora|'
    'hair removal strips|wax strips|kaltwachsstreifen|harsstrips|'
    'bandes de cire|bandas de cera|depilatory cream|enthaarungscreme|'
    'ontharingscreme|creme depilatoire|crema depilatoria|trimmer|'
    'bartschneider|baardtrimmer|tondeuse|recortadora|beard trimmer',
  ),
  PictureWords(
    ItemGlyph('💄', 'personal care'),
    'lipstick|lipsticks|lippenstift|lippenstifte|rouge a levres|'
    'rouges a levres|pintalabios|barra de labios|labial|lip gloss|'
    'lipgloss|gloss|brillo de labios|lip liner|lipliner|'
    'lippenkonturenstift|crayon a levres|perfilador de labios|makeup|'
    'make up|schminke|maquillage|maquillaje|foundation|grundierung|'
    'fond de teint|base de maquillaje|concealer|abdeckstift|correcteur|'
    'corrector|powder compact|face powder|puder|gesichtspuder|'
    'poudre libre|polvos faciales|blush|rouge|blusher|colorete|bronzer|'
    'highlighter|primer|setting spray|fixing spray|fixierspray|mascara|'
    'mascaras|wimperntusche|mascara waterproof|mascara cils|rimel|'
    'eyeliner|eyeliners|eyeliner pencil|kajal|kajalstift|crayon yeux|'
    'lapiz de ojos|delineador|eyeshadow|eye shadow|lidschatten|'
    'oogschaduw|fard a paupieres|sombra de ojos|sombras de ojos|'
    'eyebrow pencil|augenbrauenstift|wenkbrauwpotlood|crayon sourcils|'
    'lapiz de cejas|eyebrow gel|augenbrauengel|wenkbrauwgel|'
    'gel sourcils|gel de cejas|makeup brush|make up brush|pinsel|'
    'schminkpinsel|kwast|make up kwast|pinceau|pinceau maquillage|'
    'brocha|brocha de maquillaje|beauty blender|makeup sponge|'
    'make up schwamm|powder puff|puderquaste|eyelash curler|'
    'wimpernzange|wimperkruller|recourbe cils|rizador de pestanas|'
    'false eyelashes|falsche wimpern|nepwimpers|faux cils|'
    'pestanas postizas|maybelline|catrice|essence|rimmel|loreal make up|'
    'nyx',
  ),
  PictureWords(
    ItemGlyph('💅', 'personal care'),
    'nail polish|nail varnish|nagellack|nagellakken|nagellak|'
    'vernis a ongles|vernis|esmalte|esmalte de unas|pintaunas|'
    'nail polish remover|nagellackentferner|nagellakremover|dissolvant|'
    'quitaesmalte|nail file|nail files|nagelfeile|nagelvijl|'
    'lime a ongles|lima de unas|nail clippers|nail clipper|nagelknipser|'
    'nagelknipper|coupe ongles|cortaunas|nail scissors|nagelschere|'
    'nagelschaar|ciseaux a ongles|tijeras de unas|cuticle oil|'
    'nagelhautol|nagelriemolie|huile cuticules|aceite de cuticulas|'
    'cuticle pusher|cuticle stick|cuticle remover|nagelhautentferner|'
    'nail brush|nagelburste|nagelborstel|brosse a ongles|'
    'cepillo de unas|top coat|base coat|unterlack|nail art|nagelsticker|'
    'gel nails|gelnagels|press on nails|kunstnagels|faux ongles|'
    'unas postizas|manicure set|manikure set|manicureset|'
    'set de manucure|set de manicura|pedicure|pedikure|pumice stone|'
    'bimsstein|puimsteen|pierre ponce|piedra pomez|foot file|'
    'hornhautfeile|eeltvijl|rape a pieds|lima de pies',
  ),
  PictureWords(
    ItemGlyph('🪮', 'personal care'),
    'comb|combs|kamm|kamme|kam|kammen|peigne|peignes|peine|peines|'
    'hairbrush|hairbrushes|haarburste|haarbursten|haarborstel|'
    'haarborstels|brosse a cheveux|cepillo de pelo|cepillo para el pelo|'
    'detangling brush|entwirrburste|tangle teezer|hair clips|'
    'haarspangen|haarklammern|haarspeldjes|haarclips|barrettes|'
    'pinces a cheveux|horquillas|pinzas de pelo|hair ties|haargummis|'
    'haargummi|haarelastiekjes|haarelastiek|elastiques a cheveux|'
    'chouchou|chouchous|gomas de pelo|coleteros|scrunchie|scrunchies|'
    'bobby pins|haarnadeln|schuifspeldjes|epingles a cheveux|headband|'
    'headbands|haarreif|haarband|stirnband|bandeau|serre tete|diadema|'
    'cinta de pelo|hair rollers|lockenwickler|krulspelden|bigoudis|'
    'rulos|hair barrettes|children s hairbrush|baby hairbrush|baby comb|'
    'children s comb|kinderkamm|kinderburste',
  ),
  PictureWords(
    ItemGlyph('🧽', 'household'),
    'sponge|sponges|schwamm|schwamme|spulschwamm|spulschwamme|'
    'putzschwamm|putzschwamme|spons|sponzen|sponsje|sponsjes|'
    'schuursponsje|schuursponsjes|eponge|eponges|eponge grattante|'
    'esponja|esponjas|estropajo|estropajos|scourer|scourers|'
    'scouring pad|scouring pads|scheuerschwamm|topfreiniger|pannenspons|'
    'tampon a recurer|nanapad|cleaning cloth|cleaning cloths|'
    'microfibre cloth|microfiber cloth|microfiber cloths|mikrofasertuch|'
    'mikrofasertucher|putztuch|putztucher|putzlappen|lappen|spultuch|'
    'spultucher|wischtuch|wischtucher|vaatdoek|vaatdoeken|'
    'schoonmaakdoek|schoonmaakdoekjes|microvezeldoek|microvezeldoeken|'
    'vaatdoekjes|chiffon|chiffons|chiffon microfibre|lavette|lavettes|'
    'torchon|torchons|serpilliere|bayeta|bayetas|bayeta de microfibra|'
    'trapo|trapos|dust cloth|staubtuch|staubtucher|stofdoek|stofdoeken|'
    'chiffon a poussiere|trapo del polvo|polishing cloth|poliertuch|'
    'poetsdoek|chiffon de polissage|gamuza|cloth rag|window chamois|'
    'fensterleder|zeem|zemen|peau de chamois|gamuza para cristales|'
    'tea towel|tea towels|dish towel|dish towels|geschirrtuch|'
    'geschirrtucher|theedoek|theedoeken|torchon de cuisine|'
    'trapo de cocina|pano de cocina|kitchen towel cloth|swiffer|'
    'swiffer tucher',
  ),
  PictureWords(
    ItemGlyph('🧹', 'household'),
    'broom|brooms|besen|bezem|bezems|balai|balais|escoba|escobas|'
    'dustpan|kehrblech|kehrschaufel|handfeger|stoffer en blik|stoffer|'
    'blik en veger|pelle a poussiere|recogedor|mop|mops|wischmopp|'
    'wischmop|mopp|mop head|mop refill|mop refill head|dweil|dweilen|'
    'zwabber|vloerwisser|serpilliere balai|balai serpilliere|fregona|'
    'fregonas|mocho|floor mop|bodenwischer|wischer|spray mop|'
    'swiffer mop|steam mop|dampfreiniger|stoomreiniger|nettoyeur vapeur|'
    'vaporeta|steam brush|scrub brush|scrubbing brush|putzburste|'
    'scheuerburste|schrubber|schrobber|schrobborstel|brosse a recurer|'
    'cepillo de fregar|cepillo de limpieza|cleaning brush|dish brush|'
    'spulburste|afwasborstel|brosse vaisselle|cepillo para platos|'
    'bottle brush|flaschenburste|flessenborstel|goupillon|'
    'escobilla para botellas|toilet brush|kloburste|wc burste|'
    'toiletborstel|brosse wc|escobilla|escobilla wc|carpet brush|'
    'teppichburste|tapijtborstel|brosse a tapis|cepillo para alfombras|'
    'shoe brush|schuhburste|schoenborstel|brosse a chaussures|'
    'cepillo para zapatos|kitchen brush|plastic brush|window squeegee|'
    'fensterabzieher|abzieher|raamwisser|trekker|raclette vitres|'
    'limpiacristales rasqueta|lint roller|fusselrolle|pluizenroller|'
    'rouleau anti peluches|quitapelusas|duster|staubwedel|plumeau|'
    'stofplumeau|plumero|vacuum bags|staubsaugerbeutel|stofzuigerzakken|'
    'sacs aspirateur|bolsas de aspiradora|vacuum cleaner|staubsauger|'
    'stofzuiger|aspirateur|aspiradora|dust bags|raclette a vitres|'
    'burste|bursten|kuchenburste',
  ),
  PictureWords(
    ItemGlyph('🪣', 'household'),
    'bucket|buckets|eimer|putzeimer|wischeimer|emmer|emmers|'
    'schoonmaakemmer|seau|seaux|seau menage|cubo de fregar|balde|baldes|'
    'mop bucket|bucket with wringer|putzeimer mit presse',
  ),
  PictureWords(
    ItemGlyph('🧺', 'household'),
    'laundry|wasche|was|lessive|colada|ropa sucia|laundry detergent|'
    'detergent|detergents|laundry powder|washing powder|waschpulver|'
    'vollwaschmittel|colorwaschmittel|feinwaschmittel|waschmittel|'
    'flussigwaschmittel|wasmiddel|waspoeder|vloeibaar wasmiddel|'
    'wasmiddel kleur|lessive liquide|lessive en poudre|lessives|'
    'detergente|detergente liquido|detergente en polvo|'
    'detergente para ropa|laundry pods|laundry capsules|'
    'waschmittelkapseln|caps|pods|wascapsules|wasmiddelcapsules|'
    'capsules de lessive|capsulas de detergente|ariel|tide|dash|skip|'
    'omo|wolite|perwoll|fabric softener|softener|weichspuler|'
    'wasverzachter|wasverzachters|adoucissant|adoucissants|'
    'assouplissant|suavizante|suavizantes|lenor|comfort|downy|vernel|'
    'stain remover|stain remover spray|fleckenentferner|'
    'vlekkenverwijderaar|vlekverwijderaar|detachant|anti taches|'
    'quitamanchas|vanish|sil|dr beckmann|oxygen stain remover|'
    'laundry basket|wascheskorb|waschekorb|wasmand|wasmanden|'
    'panier a linge|cesto de la ropa|cesta de la ropa|laundry bag|'
    'waschesack|waschenetz|waszak|wasnet|filet a linge|bolsa de lavado|'
    'clothespin|clothespins|clothes pegs|pegs|wascheklammern|'
    'wasknijpers|wasknijper|pinces a linge|pinzas de la ropa|'
    'clothesline|waescheleine|wascheleine|waslijn|corde a linge|'
    'tendedero|cuerda de tender|drying rack|waschestander|wasrek|'
    'droogrek|etendoir|sechoir a linge|tendedero plegable|'
    'tumble dryer sheets|dryer sheets|trocknertucher|'
    'droogtrommeldoekjes|lingettes seche linge|toallitas para secadora|'
    'tumble dryer|waschetrockner|droger|wasdroger|seche linge|secadora|'
    'washing machine|waschmaschine|wasmachine|lave linge|lavadora|'
    'ironing board|bugelbrett|strijkplank|table a repasser|'
    'tabla de planchar|bugeleisen|strijkijzer|fer a repasser|'
    'plancha de ropa|ironing water|bugelwasser|strijkwater|'
    'eau de repassage|agua de planchado|starch spray|waschestarke|'
    'strijkspray|amidon|apresto|hygiene rinse|hygienespuler|'
    'wasmachinereiniger|waschmaschinenreiniger|nettoyant lave linge|'
    'limpiador lavadora|colour catcher|farbfangtucher|kleurvangers|'
    'lingettes anti decoloration|toallitas atrapacolor',
  ),
  PictureWords(
    ItemGlyph('🗑', 'household'),
    'bin bags|bin bag|bin liners|trash bags|trash bag|garbage bags|'
    'garbage bag|rubbish bags|waste bags|mullbeutel|mullsacke|mullsack|'
    'mulltuten|abfallbeutel|abfallsacke|vuilniszakken|vuilniszak|'
    'afvalzakken|afvalzak|pedaalemmerzakken|sacs poubelle|sac poubelle|'
    'sacs a dechets|bolsas de basura|bolsa de basura|bolsas basura|'
    'compost bags|bioabfallbeutel|biomullbeutel|compostzakken|'
    'gft zakken|sacs compostables|bolsas compostables|bin|bins|'
    'trash can|trash cans|garbage can|wastebasket|mulleimer|abfalleimer|'
    'treteimer|vuilnisbak|vuilnisbakken|prullenbak|prullenbakken|'
    'pedaalemmer|poubelle|poubelles|cubo de basura|papelera|'
    'recycling bags|gelbe sacke|pmd zakken|sacs de tri|'
    'bolsas de reciclaje|dog poop bags|hundekotbeutel|poepzakjes|'
    'sacs a crottes|bolsas para excrementos',
  ),
  PictureWords(
    ItemGlyph('🔋', 'household'),
    'battery|batteries|batterie|batterien|akku|akkus|batterij|'
    'batterijen|oplaadbare batterijen|pile|piles|piles rechargeables|'
    'pila|pilas|pilas recargables|aa batteries|aaa batteries|'
    'aa batterien|aaa batterien|mignon batterien|micro batterien|'
    'knopfzelle|knopfzellen|knoopcel|knoopcellen|pile bouton|'
    'piles bouton|pila de boton|button cell|button cells|coin cell|'
    'duracell|varta|energizer|power bank|powerbank|powerbanks|'
    'batterie externe|bateria externa|rechargeable batteries',
  ),
  PictureWords(
    ItemGlyph('💡', 'household'),
    'light bulb|light bulbs|lightbulb|lightbulbs|bulb|bulbs|led bulb|'
    'led bulbs|gluhbirne|gluhbirnen|leuchtmittel|led lampe|led lampen|'
    'energiesparlampe|lampe|lampen|lamp|gloeilamp|gloeilampen|ledlamp|'
    'led lampjes|spaarlamp|ampoule|ampoules|ampoule led|ampoules led|'
    'bombilla|bombillas|bombilla led|bombillas led|halogen bulb|'
    'halogenlampe|halogeenlamp|ampoule halogene|bombilla halogena|'
    'fluorescent tube|leuchtstoffrohre|tl buis|tube fluorescent|'
    'tubo fluorescente|night light|nachtlicht|nachtlampje|veilleuse|'
    'luz nocturna|torch|flashlight|taschenlampe|zaklamp|zaklampen|'
    'lampe torche|lampe de poche|linterna|linternas|fairy lights|'
    'lichterkette|lichterketten|lichtsnoer|lichtslinger|'
    'guirlande lumineuse|guirnalda de luces|guirnalda luminosa|'
    'string lights',
  ),
  PictureWords(
    ItemGlyph('🔌', 'household'),
    'plug|plugs|stecker|stekker|stekkers|prise|prises|enchufe|enchufes|'
    'adapter|adapters|adaptateur|adaptador|travel adapter|reiseadapter|'
    'reisstekker|adaptateur de voyage|adaptador de viaje|extension cord|'
    'extension cable|extension lead|verlangerungskabel|verlengsnoer|'
    'verlengkabel|rallonge|rallonges|alargador|alargadores|'
    'cable alargador|power strip|mehrfachsteckdose|steckdosenleiste|'
    'stekkerdoos|stekkerdozen|multiprise|multiprises|regleta|regletas|'
    'charger|chargers|ladegerat|ladekabel|oplader|opladers|oplaadkabel|'
    'chargeur|chargeurs|cable de charge|cargador|cargadores|'
    'cable de carga|usb cable|usb kabel|cable usb|lightning cable|'
    'usb c cable|usb c kabel|hdmi cable|hdmi kabel|cable hdmi|'
    'phone charger|handy ladegerat|cable|cables|kabel|kabels|'
    'cable electrique|timer switch|zeitschaltuhr|tijdschakelaar|'
    'minuterie|temporizador|smart plug|wlan steckdose|slimme stekker|'
    'prise connectee|enchufe inteligente',
  ),
  PictureWords(
    ItemGlyph('🕯', 'household'),
    'candle|candles|kerze|kerzen|stumpenkerze|stumpenkerzen|stabkerzen|'
    'tafelkerzen|duftkerze|duftkerzen|kaars|kaarsen|stompkaarsen|'
    'dinerkaarsen|geurkaars|geurkaarsen|bougie|bougies|bougie parfumee|'
    'bougies parfumees|vela|velas|vela aromatica|velas aromaticas|'
    'tealights|tealight|tea lights|tea light|teelichter|teelicht|'
    'teelichte|theelichtjes|theelichten|waxinelichtjes|'
    'bougies chauffe plat|chauffe plats|velas de te|velitas|'
    'scented candles|birthday candles|geburtstagskerzen|'
    'verjaardagskaarsjes|bougies d anniversaire|velas de cumpleanos|'
    'grave candles|grablichter|grabkerzen|lichtjes|lumignons|'
    'lamparillas|matches|streichholzer|zundholzer|lucifers|allumettes|'
    'cerillas|fosforos|lighter|lighters|feuerzeug|feuerzeuge|aansteker|'
    'aanstekers|briquet|briquets|mechero|mecheros|encendedor|'
    'stabfeuerzeug|incense|raucherstabchen|wierook|wierookstokjes|'
    'encens|batonnets d encens|incienso|varitas de incienso|diffuser|'
    'duftstabchen|raumduft|geurstokjes|diffuseur|'
    'ambientador de varillas|air freshener|lufterfrischer|raumspray|'
    'luchtverfrisser|desodorisant|desodorisant d interieur|ambientador|'
    'ambientadores|febreze|airwick|air wick|glade|ambi pur',
  ),
  PictureWords(
    ItemGlyph('🧷', 'household'),
    'safety pin|safety pins|sicherheitsnadel|sicherheitsnadeln|'
    'veiligheidsspeld|veiligheidsspelden|epingle de surete|'
    'epingles de surete|epingle a nourrice|imperdible|imperdibles|pins|'
    'stecknadeln|spelden|epingles|alfileres|clothes pins safety',
  ),
  PictureWords(
    ItemGlyph('🧵', 'household'),
    'thread|sewing thread|nahgarn|garn|naaigaren|garen|fil a coudre|fil|'
    'hilo de coser|sewing kit|nahset|naaiset|naaidoos|kit de couture|'
    'kit de costura|sewing needles|nahnadeln|naalden|naainaalden|'
    'aiguilles a coudre|agujas de coser|needle|needles|nadel|nadeln|'
    'naald|aiguille|aiguilles|aguja|agujas|button|buttons|knopfe|knopen|'
    'boutons|botones|elastic band|gummiband|elastiek|elastique|'
    'goma elastica|ribbon|geschenkband|schleifenband|lint|ruban|'
    'cinta de regalo',
  ),
  PictureWords(
    ItemGlyph('🧶', 'household'),
    'yarn|wool|wolle|strickwolle|garen wol|wol|breiwol|laine|'
    'laine a tricoter|lana|lana para tejer|knitting needles|'
    'stricknadeln|breinaalden|aiguilles a tricoter|agujas de tejer|'
    'crochet hook|hakelnadel|haaknaald|crochet|ganchillo',
  ),
  PictureWords(
    ItemGlyph('🧯', 'household'),
    'fire extinguisher|feuerloscher|brandblusser|blusser|extincteur|'
    'extintor|extintores|fire blanket|loschdecke|blusdeken|'
    'couverture anti feu|manta ignifuga|smoke detector|rauchmelder|'
    'rookmelder|detecteur de fumee|detector de humo|smoke alarm|'
    'carbon monoxide detector|co melder|detecteur de monoxyde|'
    'detector de monoxido',
  ),
  PictureWords(
    ItemGlyph('🪠', 'household'),
    'plunger|plungers|saugglocke|pumpel|gummisauger|ontstopper rubber|'
    'plopper|ontstoppingsplopper|ventouse|ventouse wc|desatascador|'
    'desatascadores|toilet plunger',
  ),
  PictureWords(
    ItemGlyph('🧤', 'household'),
    'gloves|glove|handschuhe|handschuh|handschoenen|handschoen|gants|'
    'gant|guantes|guante|rubber gloves|gummihandschuhe|'
    'haushaltshandschuhe|putzhandschuhe|spulhandschuhe|'
    'huishoudhandschoenen|rubberen handschoenen|schoonmaakhandschoenen|'
    'gants menagers|gants de menage|gants en caoutchouc|guantes de goma|'
    'guantes de limpieza|disposable gloves|einweghandschuhe|'
    'wegwerphandschoenen|gants jetables|guantes desechables|'
    'nitrile gloves|nitrilhandschuhe|nitril handschoenen|gants nitrile|'
    'guantes de nitrilo|household gloves|cleaning gloves|'
    'gardening gloves|gartenhandschuhe|tuinhandschoenen|'
    'gants de jardinage|guantes de jardineria|oven gloves|oven glove|'
    'oven mitts|ofenhandschuhe|topflappen|ovenwanten|pannenlappen|'
    'gants de cuisine|manique|maniques|manopla de horno|manoplas|'
    'agarraderas|winter gloves|mittens|faustlinge|wanten|moufles|'
    'manoplas de invierno',
  ),
  PictureWords(
    ItemGlyph('🧦', 'household'),
    'socks|sock|socken|strumpfe|sokken|sok|chaussettes|chaussette|'
    'calcetines|calcetin|tights|strumpfhose|strumpfhosen|panty|panties|'
    'maillot|collants|collant|medias|pantis|underwear|unterwasche|'
    'ondergoed|sous vetements|ropa interior|boxershorts|boxers|'
    'onderbroeken|calecons|calzoncillos|slips|unterhosen|bragas',
  ),
  PictureWords(
    ItemGlyph('🧸', 'baby'),
    'toy|toys|spielzeug|spielsachen|speelgoed|jouet|jouets|juguete|'
    'juguetes|teddy|teddy bear|teddybar|kuscheltier|kuscheltiere|'
    'knuffel|knuffels|knuffelbeer|peluche|peluches|doudou|doudous|'
    'osito de peluche|baby toys|babyspielzeug|babyspeelgoed|jouets bebe|'
    'juguetes de bebe|baby rattle|rassel|rammelaar|hochet|sonajero|'
    'baby bath toys|badespielzeug|badspeelgoed|jouets de bain|'
    'juguetes de bano|bath toys|rubber duck|quietscheente|badeendje|'
    'canard de bain|patito de goma|lego|duplo bricks|playmobil|puzzle|'
    'puzzles|bausteine|blokken|bloques|crayons|wachsmalstifte|'
    'waskrijtjes|crayons de cire|colouring book|malbuch|kleurboek|'
    'cahier de coloriage|libro para colorear|play dough|knete|klei|'
    'pate a modeler|plastilina|bubbles toy|seifenblasen|bellenblaas|'
    'bulles de savon|pompas de jabon|balloons|luftballons|ballonnen|'
    'ballons|globos|balloon|ballon|luftballon|globo',
  ),
  PictureWords(
    ItemGlyph('💊', 'health'),
    'medicine|medicines|medication|medicament|medicaments|medikament|'
    'medikamente|arznei|arzneimittel|medicijn|medicijnen|geneesmiddelen|'
    'medicamento|medicamentos|medicina|medicinas|pills|pill|tablets|'
    'tablet|tabletten|tablette|tablettes|comprimes|comprime|comprimidos|'
    'comprimido|pastillas|pastilla|pillen|capsules|capsule|kapseln|'
    'kapsel|gelules|capsulas|caplets|dragees medicinales|'
    'effervescent tablets|brausetabletten|bruistabletten|'
    'comprimes effervescents|comprimidos efervescentes|lozenges|'
    'throat lozenges|halsbonbons|lutschtabletten|keelpastilles|'
    'zuigtabletten|pastilles pour la gorge|pastillas para la garganta|'
    'cough drops|hustenbonbons|hoestsnoepjes|cough syrup|hustensaft|'
    'hustensirup|hoestsiroop|hoestdrank|sirop contre la toux|'
    'sirop pour la toux|jarabe para la tos|nasal spray|nasenspray|'
    'neusspray|spray nasal|eye drops|augentropfen|oogdruppels|collyre|'
    'gotas para los ojos|colirio|ear drops|ohrentropfen|oordruppels|'
    'gouttes auriculaires|painkillers|painkiller|pain relief|'
    'schmerzmittel|schmerztabletten|pijnstillers|pijnstiller|'
    'antidouleur|antalgique|analgesico|analgesicos|ibuprofen|ibuprofeno|'
    'ibuprofene|paracetamol|acetaminophen|tylenol|aspirin|aspirine|'
    'aspirina|ass|voltaren|diclofenac|nurofen|advil|dafalgan|doliprane|'
    'efferalgan|gelocatil|antihistamine|antihistaminika|'
    'antihistaminicum|antihistaminique|antihistaminico|allergy tablets|'
    'allergietabletten|cetirizin|cetirizine|loratadin|loratadine|'
    'antacid|sodbrennen tabletten|maagzuurremmers|rennie|gaviscon|'
    'omeprazol|omeprazole|laxative|abfuhrmittel|laxeermiddel|laxatif|'
    'laxante|imodium|loperamid|diarrhea tablets|durchfalltabletten|'
    'probiotics|probiotika|probiotica|probiotiques|probioticos|'
    'probiotic capsules|vitamin|vitamins|vitamine|vitamines|vitaminen|'
    'vitaminas|multivitamin|multivitamins|multivitamine|multivitamines|'
    'multivitaminas|vitamin c|vitamin d|vitamin b|vitamin b complex|'
    'vitamin e|vitamin a|vitamin k|vitamine c|vitamine d|vitamina c|'
    'vitamina d|supplements|supplement|nahrungserganzungsmittel|'
    'nahrungserganzung|supplementen|voedingssupplementen|'
    'complements alimentaires|complement alimentaire|suplementos|'
    'suplemento|suplementos alimenticios|magnesium|magnesium tablets|'
    'magnesium citrate|magnesio|calcium|calcium tablets|kalzium|calcio|'
    'zinc|zink|zinc tablets|iron tablets|eisentabletten|ijzertabletten|'
    'fer comprimes|hierro|omega|omega capsules|fish oil capsules|'
    'fischolkapseln|visoliecapsules|capsules d huile de poisson|'
    'capsulas de aceite de pescado|krill oil|folic acid|folsaure|'
    'foliumzuur|acide folique|acido folico|biotin|biotine|biotina|'
    'melatonin|melatonine|melatonina|valerian|baldrian|valeriaan|'
    'valeriane|valeriana|echinacea|ginseng|ginkgo|curcuma capsules|'
    'turmeric capsules|kurkuma kapseln|glucosamine|collagen|kollagen|'
    'collageen|collagene|colageno|coenzym q|coenzyme q|selenium|selen|'
    'selenio|iodine|jod|jodium|iode|yodo|potassium|kalium|potasio|'
    'lecithin|lecithine|spirulina|chlorella|moringa capsules|'
    'ashwagandha|maca|maca capsules|elderberry capsules|zink tabletten|'
    'vitamin tabletten|kautabletten|chewable tablets|kauwtabletten|'
    'comprimes a croquer|comprimidos masticables|gummies vitamins|'
    'vitamin gummies|vitamingummis|kindervitamine|pregnancy vitamins|'
    'schwangerschaftsvitamine|zwangerschapsvitamines|nicotine patches|'
    'nikotinpflaster|nicotinepleisters|patchs nicotine|'
    'parches de nicotina|nicotine gum|nikotinkaugummi|nicotinekauwgom|'
    'chicle de nicotina|contraceptive pill|antibabypille|pil|pilule|'
    'pildora anticonceptiva|morning after pill|pille danach|'
    'morning after pil|pilule du lendemain|pildora del dia despues|'
    'prescription|rezept|recept|ordonnance|receta|pharmacy|apotheke|'
    'apotheek|pharmacie|farmacia|drugstore|drogerie|drogisterij|'
    'droguerie|drogueria|pill box|pillendose|tablettendose|pillendoos|'
    'pilulier|pastillero|first aid kit|verbandskasten|erste hilfe set|'
    'ehbo doos|ehbo kit|trousse de premiers secours|botiquin|'
    'cold medicine|erkaltungsmittel|grippostad|wick medinait|wick|vicks|'
    'vicks vaporub|erkaltungsbalsam|ointment|salbe|salben|zalf|zalven|'
    'pommade|creme medicinale|pomada|pomadas|cream medicated|wundsalbe|'
    'heilsalbe|bepanthen salbe|zinc ointment|zinksalbe|zinkzalf|'
    'pommade a l oxyde de zinc|pomada de zinc|arnica|arnika|antiseptic|'
    'antiseptikum|antisepticum|antiseptique|antiseptico|betadine|'
    'betaisodona|iodine solution|jodtinktur|jodium tinctuur|wound spray|'
    'wundspray|wondspray|spray cicatrisant|spray para heridas|'
    'protein powder|proteinpulver|eiwitpoeder|proteine en poudre|'
    'proteina en polvo|whey protein|creatine|kreatin|creatina|bcaa|'
    'electrolytes|elektrolyte|elektrolyten|electrolitos|ors|'
    'oral rehydration salts|elotrans|rehydratatie zouten',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🩹', 'health'),
    'plasters|plaster|sticking plasters|pflaster|heftpflaster|'
    'wundpflaster|pflasterstrips|pleisters|pleister|wondpleisters|'
    'pansement|pansements|tiritas|tirita|apositos|curitas|band aid|'
    'band aids|bandaid|bandaids|hansaplast|bandage|bandages|verband|'
    'verbande|mullbinde|mullbinden|elastic bandage|elastische binde|'
    'zwachtel|windsel|bande|bandes|venda|vendas|gauze|gauze pads|mull|'
    'mullkompressen|kompressen|gaasjes|steriele gaasjes|compresses|'
    'compresses steriles|gasas|gasas esteriles|blister plasters|'
    'blasenpflaster|blarenpleisters|pansements ampoules|'
    'apositos para ampollas|compeed|medical tape|tape|leukoplast|'
    'hechtpleister|sparadrap|esparadrapo|kinesio tape|wound dressing|'
    'wundauflage|wondverband|steri strips|liquid plaster|'
    'flussiges pflaster',
  ),
  PictureWords(
    ItemGlyph('🌡', 'health'),
    'thermometer|thermometers|fieberthermometer|koortsthermometer|'
    'thermometre|thermometres|termometro|termometros|'
    'digital thermometer|digitales thermometer|ear thermometer|'
    'ohrthermometer|oorthermometer|thermometre auriculaire|'
    'termometro de oido|forehead thermometer|stirnthermometer|'
    'voorhoofdthermometer|baby thermometer|baby bath thermometer|'
    'badethermometer|badthermometer|thermometre de bain|'
    'termometro de bano|meat thermometer|bratenthermometer|'
    'vleesthermometer|thermometre de cuisson|termometro de cocina|'
    'room thermometer|raumthermometer',
  ),
  PictureWords(
    ItemGlyph('🍼', 'baby'),
    'baby food|babynahrung|babykost|beikost|babyvoeding|petits pots|'
    'petit pot|pots bebe|alimentation bebe|comida para bebe|'
    'comida de bebe|potitos|potito|baby jar|babyglaschen|babybrei|'
    'milchbrei|pap baby|bouillie bebe|papilla|papillas|'
    'cereales para bebe|baby cereal|baby porridge|getreidebrei|'
    'fruit puree|fruit pouches|quetschies|quetschbeutel|knijpfruit|'
    'knijpzakjes|gourde de compote|gourdes|bolsitas de fruta|formula|'
    'baby formula|infant formula|baby milk|sauglingsmilch|'
    'sauglingsnahrung|pre milch|pre nahrung|anfangsmilch|folgemilch|'
    'kindermilch|flesvoeding|zuigelingenvoeding|opvolgmelk|groeimelk|'
    'lait infantile|lait bebe|lait premier age|lait deuxieme age|'
    'lait de croissance|leche infantil|leche de continuacion|'
    'leche de crecimiento|leche de formula|aptamil|hipp|milupa|nutrilon|'
    'bebivita|humana|nan|gallia|guigoz|bledina|nestle bebe|almiron|'
    'baby bottle|baby bottles|babyflasche|babyflaschen|flaschchen|'
    'milchflasche|zuigfles|zuigflessen|babyfles|biberon|biberons|'
    'biberones|baby bottle with handle|teats|sauger|trinksauger|spenen|'
    'tetine|tetines|tetinas|baby bottle warmer|flaschenwarmer|'
    'flessenwarmer|chauffe biberon|calientabiberones|sterilizer|'
    'sterilisator|vaporisator|sterilisateur|esterilizador|'
    'baby sippy cup|sippy cup|trinklernbecher|schnabeltasse|tuitbeker|'
    'oefenbeker|tasse d apprentissage|vaso de aprendizaje|'
    'vaso antiderrame|breast pump|milchpumpe|kolfapparaat|tire lait|'
    'sacaleches|breast pads|stilleinlagen|zoogkompressen|'
    'coussinets d allaitement|discos de lactancia|breastfeeding set|'
    'stillset',
  ),
  PictureWords(
    ItemGlyph('👶', 'baby'),
    'baby|babys|babies|bebe|bebes|nappies|nappy|diapers|diaper|windeln|'
    'windel|pampers|luiers|luier|couches|couche|couches bebe|panales|'
    'panal|swim nappies|schwimmwindeln|zwemluiers|couches de bain|'
    'panales de agua|pull ups|pants windeln|luierbroekjes|culottes|'
    'panales braguita|wipes|baby wipes|feuchttucher|babytucher|'
    'feuchte tucher|billendoekjes|vochtige doekjes|babydoekjes|'
    'lingettes|lingettes bebe|toallitas|toallitas humedas|'
    'toallitas de bebe|pacifier|pacifiers|dummy|dummies|schnuller|'
    'nuckel|fopspeen|fopspenen|speen|tetine bebe|sucette bebe|chupete|'
    'chupetes|chupa|teething ring|beissring|bijtring|'
    'anneau de dentition|mordedor|cooling teether|bib|bibs|latz|'
    'latzchen|slab|slabbetje|slabbetjes|bavoir|bavoirs|babero|baberos|'
    'baby bib|baby bib with sleeves|changing pad|wickelauflage|'
    'aankleedkussen|matelas a langer|cambiador|diaper bag|wickeltasche|'
    'luiertas|sac a langer|bolso cambiador|bolsa de panales|nappy bags|'
    'windelbeutel|luierzakjes|sacs a couches|bolsas para panales|'
    'baby bath|babybadewanne|babybad|baignoire bebe|banera bebe|'
    'baby bathtub|baby bath additive|babybad zusatz|babybadschaum|'
    'baby shampoo|babyshampoo|kindershampoo|shampooing bebe|champu bebe|'
    'baby towel|kapuzenhandtuch|badcape|cape de bain|capa de bano|'
    'baby terry towel|children s towel|baby bodysuit|body|bodys|romper|'
    'rompertje|rompertjes|rompers|body bebe|bodies bebe|baby clothes|'
    'babykleidung|babykleding|vetements bebe|ropa de bebe|baby socks|'
    'baby tights|baby hat|baby mittens|sleeping bag baby|schlafsack|'
    'babyschlafsack|slaapzak|turbulette|gigoteuse|saco de dormir|'
    'baby sleep sack|baby stroller|stroller|kinderwagen|buggy|buggies|'
    'wandelwagen|kinderwagen nl|poussette|poussettes|cochecito|'
    'carrito de bebe|silla de paseo|car seat|kindersitz|autositz|'
    'maxi cosi|maxicosi|autostoel|autostoeltje|siege auto|'
    'silla de coche|silla de auto|baby car seat|children s car seat|'
    'car seat cover|high chair|hochstuhl|kinderstoel|chaise haute|trona|'
    'baby high chair|travel cot|reisebett|campingbedje|lit parapluie|'
    'cuna de viaje|baby travel cot|baby monitor|babyphone|babyfoon|'
    'ecoute bebe|vigilabebes|baby bouncer|babywippe|wipstoel|transat|'
    'hamaca bebe|baby swing|babyschaukel|schommelstoel baby|balancelle|'
    'columpio bebe|baby carrier|babytrage|draagzak|porte bebe|'
    'mochila portabebe|crawling shoes|krabbelschuhe|kruipslofjes|'
    'chaussons bebe|patucos|baby spoon|baby spoons|babyloffel|babylepel|'
    'cuillere bebe|cuchara de bebe|children s spoon|children s cup|'
    'children s plate|children s cutlery|children s cutlery set|'
    'children s bottle|children s dish|children s cup with lid|'
    'children s bib with crumble catcher|kindergeschirr|kinderservies|'
    'vaisselle enfant|vajilla infantil|baby basket|baby cradle pad|'
    'baby footmuff|baby dental chew|soft children s toothbrush baby|'
    'baby thermometer set|baby hair gel|potty|topfchen|potje|pot bebe|'
    'orinal|orinal infantil|toilet seat kids|toilettensitz kinder|'
    'wc verkleiner|reducteur de toilette|reductor wc|kinder|wickel|'
    'wickelunterlage|wickeltisch',
  ),
  PictureWords(
    ItemGlyph('🐾', 'pet'),
    'pet food|tierfutter|tiernahrung|dierenvoer|nourriture pour animaux|'
    'aliment pour animaux|comida para mascotas|pienso|piensos|pet|pets|'
    'haustier|huisdier|animal de compagnie|mascota|mascotas|pet bowl|'
    'futternapf|voerbak|gamelle|comedero|elevated pet bowl|'
    'double feeding bowl|pet bed|tierbett|pet carrier|transportbox|'
    'reismand|caisse de transport|transportin|flea treatment|flohmittel|'
    'vlooienmiddel|anti puces|antipulgas|flea collar|flohhalsband|'
    'vlooienband|collier anti puces|collar antipulgas|worming tablets|'
    'wurmkur|ontwormingsmiddel|vermifuge|desparasitante|pet shampoo|'
    'tiershampoo',
  ),
  PictureWords(
    ItemGlyph('🐈', 'pet'),
    'cat|cats|katze|katzen|kat|katten|poes|chat|chats|gato|gatos|kitten|'
    'kittens|katzchen|kitten food|kittenfutter|kittenvoer|cat food|'
    'katzenfutter|katzennahrung|kattenvoer|kattenbrokjes|'
    'nourriture pour chat|nourriture chat|croquettes chat|'
    'croquettes pour chat|patee pour chat|comida para gatos|'
    'comida de gato|pienso para gatos|cat dry food|cat treats|'
    'katzensnacks|kattensnoepjes|friandises chat|snacks para gatos|'
    'cat treat sticks|cat litter|katzenstreu|klumpstreu|'
    'kattenbakvulling|kattengrit|litiere|litiere pour chat|'
    'arena para gatos|arena de gato|arena sanitaria|cat litter tray|'
    'katzenklo|kattenbak|bac a litiere|arenero|catnip|katzenminze|'
    'kattenkruid|herbe a chat|hierba gatera|nebeda|cat grass|katzengras|'
    'kattengras|herbe a chat graines|hierba para gatos|cat toy|cat toys|'
    'katzenspielzeug|kattenspeelgoed|jouet pour chat|juguete para gatos|'
    'cat scratching post|kratzbaum|kratzbrett|krabpaal|arbre a chat|'
    'griffoir|rascador|rascador para gatos|cat scratch pad|'
    'cat scratching barrel|cat tunnel|katzentunnel|kattentunnel|'
    'tunnel pour chat|tunel para gatos|cat carrier|whiskas|felix|sheba|'
    'gourmet|kitekat|purina|royal canin chat|cat milk|katzenmilch|'
    'kattenmelk|lait pour chat|leche para gatos',
  ),
  PictureWords(
    ItemGlyph('🐕', 'pet'),
    'dog|dogs|hund|hunde|hond|honden|chien|chiens|perro|perros|puppy|'
    'puppies|welpe|welpen|puppy food|welpenfutter|puppyvoer|'
    'nourriture chiot|comida para cachorros|puppy dry food|dog food|'
    'hundefutter|hundenahrung|hondenvoer|hondenbrokken|brokjes|'
    'nourriture pour chien|nourriture chien|croquettes chien|'
    'croquettes pour chien|patee pour chien|comida para perros|'
    'comida de perro|pienso para perros|dog dry food|wet dog food|'
    'nassfutter hund|dog treats|hundesnacks|hundeleckerli|leckerli|'
    'leckerlis|hondensnoepjes|hondenkoekjes|friandises chien|'
    'friandises pour chien|snacks para perros|premios para perros|'
    'dog dental stick|dentastix|kaustangen|dog chew strips|dog leash|'
    'leash|leine|hundeleine|hondenriem|riem|laisse|laisses|correa|'
    'correas|correa de perro|dog collar|halsband|hundehalsband|'
    'hondenhalsband|collier pour chien|collar|collar de perro|collares|'
    'dog bed|hundebett|hundekorb|hondenmand|hondenkussen|'
    'panier pour chien|coussin pour chien|cama para perros|dog toy|'
    'dog toys|hundespielzeug|hondenspeelgoed|jouet pour chien|'
    'juguete para perros|tennis ball dog|dog shampoo|hundeshampoo|'
    'hondenshampoo|shampooing chien|champu para perros|dog coat|'
    'hundemantel|hondenjas|manteau pour chien|abrigo para perros|'
    'pedigree|frolic|chappi|cesar|royal canin|hills|bakers|dog harness|'
    'hundegeschirr|hondentuig|harnais|arnes para perros',
  ),
  PictureWords(
    ItemGlyph('🦴', 'pet'),
    'dog bone|dog bones|dog chew|dog chews|dog chew bone|dog bone treat|'
    'kauknochen|hundeknochen|kauartikel|kausnack|kauwbot|kauwbotten|'
    'hondenbot|kluif|kluiven|os a macher|os pour chien|hueso|huesos|'
    'hueso para perros|rawhide|buffelhaut|ochsenziemer|pigs ears dog|'
    'schweineohren|varkensoren|oreilles de porc|orejas de cerdo',
  ),
  PictureWords(
    ItemGlyph('🐦', 'pet'),
    'bird|birds|vogel|vogels|oiseau|oiseaux|pajaro|pajaros|ave mascota|'
    'bird seed|bird food|vogelfutter|vogelfutter mischung|vogelzaad|'
    'vogelvoer|graines pour oiseaux|nourriture oiseaux|alpiste|'
    'comida para pajaros|semillas para pajaros|'
    'bird seed sunflower hearts|budgie food|wellensittichfutter|'
    'parkietenvoer|graines perruche|comida para periquitos|budgie|'
    'budgies|wellensittich|parkiet|perruche|periquito|parrot|parrots|'
    'papagei|papegaai|perroquet|loro|canary|kanarienvogel|kanarie|'
    'canari|canario|bird sand|vogelsand|vogelzand|sable pour oiseaux|'
    'arena para pajaros|bird litter|bird bath|vogeltranke|vogelbad|'
    'bain d oiseau|bebedero para pajaros|bird bath bowl|bird suet ball|'
    'meisenknodel|meisenbollen|vetbollen|boules de graisse|'
    'bolas de sebo|fat balls|suet balls|bird feeder|vogelhaus|'
    'futterhaus|vogelhuisje|voedersilo|mangeoire|comedero para pajaros|'
    'bird food millet spray|kolbenhirse|trosgierst|millet en grappe|'
    'mijo en rama|bird cage|vogelkafig|vogelkooi|cage a oiseaux|jaula',
  ),
  PictureWords(
    ItemGlyph('🐇', 'pet'),
    'rabbit food|kaninchenfutter|konijnenvoer|nourriture lapin|'
    'comida para conejos|rabbit food hay|guinea pig|guinea pigs|'
    'meerschweinchen|cavia|cavia s|cochon d inde|cobaya|cobayas|'
    'guinea pig food|meerschweinchenfutter|caviavoer|'
    'nourriture cochon d inde|comida para cobayas|'
    'guinea pig food pellets|guinea pig bedding|hay|heu|hooi|foin|heno|'
    'hay for small animals|rabbit hay|wiesenheu|weidehooi|'
    'kleintierfutter|knaagdiervoer|nourriture rongeurs|'
    'comida para roedores|small animal bedding|kleintierstreu|'
    'knaagdierstrooisel|litiere rongeurs|lecho para roedores|bunny|'
    'kaninchen tier|konijn huisdier',
  ),
  PictureWords(
    ItemGlyph('🐹', 'pet'),
    'hamster|hamsters|hamster food|hamsterfutter|hamstervoer|'
    'nourriture hamster|comida para hamsters|hamster sand|hamstersand|'
    'hamsterzand|hamster bedding|hamsterstreu|hamsterstrooisel|gerbil|'
    'rennmaus|gerbille|jerbo|chinchilla|chinchillas|chinchillasand|degu|'
    'degus|ferret|frettchen|fret|furet|huron|rodent|nager|knaagdier|'
    'rongeur|roedor',
  ),
  PictureWords(
    ItemGlyph('🐠', 'pet'),
    'fish food|fischfutter|visvoer|nourriture poisson|'
    'nourriture pour poissons|comida para peces|flakes fish|'
    'flockenfutter|aquarium|aquariums|aquarien|acuario|acuarios|'
    'aquarium heater|aquariumheizer|aquariumverwarming|'
    'chauffage aquarium|calentador de acuario|aquarium gravel|'
    'aquariumkies|aquariumgrind|gravier aquarium|grava para acuario|'
    'aquarium plant pack|aquarium filter|aquariumfilter|filtre aquarium|'
    'filtro de acuario|aquarium plants|aquarienpflanzen|aquariumplanten|'
    'plantes aquarium|plantas de acuario|goldfish|goldfisch|goudvis|'
    'poisson rouge|pez de colores|turtle food|schildkrotenfutter|'
    'schildpaddenvoer|nourriture tortue|comida para tortugas|'
    'leatherback turtle',
  ),
  PictureWords(
    ItemGlyph('💐', 'flowers'),
    'flowers|flower|blumen|blume|bloemen|bloem boeket|fleurs|fleur|'
    'flores|flor|bouquet|bouquets|blumenstrauss|strauss|boeket|'
    'boeketten|bos bloemen|bouquet de fleurs|ramo|ramos|ramo de flores|'
    'cut flowers|schnittblumen|snijbloemen|fleurs coupees|'
    'flores cortadas|flower arrangement|gesteck|bloemstuk|'
    'composition florale|centro de flores|wreath|kranz|krans|'
    'corona de flores|advent wreath|adventskranz|adventskrans|'
    'flower food|blumennahrung|frischhaltemittel|snijbloemenvoedsel|'
    'nourriture fleurs|nutriente para flores|vase|vasen|vaas|vazen|'
    'jarron|jarrones|florero|floreros|mixed bouquet|gemischter strauss|'
    'seasonal flowers|saisonblumen|seizoensbloemen',
  ),
  PictureWords(
    ItemGlyph('🌷', 'flowers'),
    'tulip|tulips|tulpe|tulpen|tulp|tulipe|tulipes|tulipan|tulipanes|'
    'tulip tree|tulip bulbs|tulpenzwiebeln|tulpenbollen|'
    'bulbes de tulipes|bulbos de tulipan',
  ),
  PictureWords(
    ItemGlyph('🌹', 'flowers'),
    'roses|rosen|rosas|roos|rozen|red roses|rote rosen|rode rozen|'
    'roses rouges|rosas rojas|long stem roses|rose bush|rosenstrauch|'
    'rozenstruik|rosier|rosal|rosales|wild rose|heckenrose|hondsroos|'
    'eglantier|escaramujo|rosehip|hagebutte|hagebutten|rozenbottel|'
    'cynorhodon|garden roses|rose',
  ),
  PictureWords(
    ItemGlyph('🌻', 'flowers'),
    'sunflower|sunflowers|sonnenblume|sonnenblumen|zonnebloem|'
    'zonnebloemen|tournesol|tournesols|girasol|girasoles|helianthus',
  ),
  PictureWords(
    ItemGlyph('🌼', 'flowers'),
    'daisy|daisies|ganseblumchen|madeliefje|madeliefjes|paquerette|'
    'paquerettes|margarita flor|margaritas flor|marguerite|marguerites|'
    'margerite|margeriten|margriet|margrieten|gerbera|gerberas|'
    'chrysanthemum|chrysanthemums|chrysantheme|chrysanthemen|chrysant|'
    'chrysanten|crisantemo|crisantemos|aster|asters|astern|marigold|'
    'marigolds|ringelblume|ringelblumen|goudsbloem|souci|calendula|'
    'calendulas|cosmos|cosmea|coreopsis|madchenauge|meisjesogen|'
    'coneflower|sonnenhut|zonnehoed|echinacee|equinacea|rudbeckia|'
    'shasta daisy|chamomile flower|kamillenblute|kamillenbluten|'
    'camomille fleur|dahlia|dahlias|dahlien|dahlia s|dalia|dalias|'
    'zinnia|zinnias|zinnien|zinia|daffodil|daffodils|narzisse|narzissen|'
    'osterglocke|osterglocken|narcis|narcissen|paasbloem|jonquille|'
    'jonquilles|narcisse|narcisses|narciso|narcisos|yellow daffodil|'
    'primrose|primroses|primel|primeln|sleutelbloem|primula|primevere|'
    'primeveres|primavera flor|pansy|pansies|stiefmutterchen|viooltje|'
    'viooltjes|pensee|pensees|pensamiento|pensamientos|violet|violets|'
    'veilchen|viool|violette|violettes|violeta|violetas|buttercup|'
    'butterblume|boterbloem|bouton d or|boton de oro|edelweiss|'
    'strawflower|strohblume|strobloem|immortelle|siempreviva|anemone|'
    'anemonen|anemoon|anemone du japon|japanese anemone|anemona|'
    'globe flower|trollblume|cupflower|cranesbill|storchschnabel|'
    'ooievaarsbek|geranium|geraniums|geranien|geranie|geranio|geranios|'
    'pelargonie|pelargonien|pelargonium|winter aconite|winterling|'
    'spring snowflake|marzenbecher|lenteklokje|niveole|'
    'campanilla de invierno|pasqueflower|kuchenschelle|wildemanskruid|'
    'anemone pulsatille|pulsatila|scabiosa|skabiose|duifkruid|scabieuse|'
    'escabiosa',
  ),
  PictureWords(
    ItemGlyph('🌸', 'flowers'),
    'blossom|blossoms|bluten|bloesem|bloesems|fleurs de cerisier|'
    'flor de cerezo|cherry blossom|kirschblute|kersenbloesem|'
    'almond blossom|mandelblute|amandelbloesem|fleur d amandier|'
    'flor de almendro|flowering almond|orchid|orchids|orchidee|'
    'orchideen|orchideeen|orquidea|orquideas|phalaenopsis|peony|peonies|'
    'pfingstrose|pfingstrosen|pioen|pioenen|pioenroos|pioenrozen|'
    'pivoine|pivoines|peonia|peonias|carnation|carnations|nelke|nelken|'
    'anjer|anjers|oeillet|oeillets|clavel|claveles|lily|lilies|lilie|'
    'lilien|lelie|lelies|lys|lis|lirio|lirios|azucena|azucenas|'
    'madonna lily|madonnenlilie|lily of the valley|maiglockchen|'
    'lelietje van dalen|muguet|lirio de los valles|freesia|freesias|'
    'freesien|fresia|fresias|gladiolus|gladioli|gladiolen|gladiool|'
    'glaieul|glaieuls|gladiolo|gladiolos|sword lily|camellia|camellias|'
    'kamelie|kamelien|camelia|camelias|azalea|azaleas|azaleen|azalee|'
    'azalees|rhododendron|rhododendrons|rododendro|hibiscus flower|'
    'hibiskus|hibiscus plant|hibisco|bougainvillea|bougainvillee|'
    'buganvilla|oleander|oleanders|laurier rose|adelfa|jasmine|jasmin|'
    'jasmijn|jazmin|gardenia|gardenias|gardenie|dipladenia|mandevilla|'
    'fuchsia|fuchsias|fuchsie|fuchsien|fucsia|cyclamen|cyclamens|'
    'alpenveilchen|cyclaam|ciclamen|ciclamenes|begonia|begonias|begonie|'
    'begonien|amaryllis|amaryllissen|ritterstern|amarilis|poinsettia|'
    'poinsettias|weihnachtsstern|kerstster|etoile de noel|'
    'flor de pascua|anthurium|anthuriums|flamingoblume|flamingoplant|'
    'anturio|bleeding heart|tranendes herz|gebroken hartje|'
    'coeur de marie|corazon sangrante|passion flower|blue passionflower|'
    'passionsblume|passiebloem|passiflore|pasiflora|flor de la pasion|'
    'snapdragon|snapdragons|lowenmaul|leeuwenbek|muflier|boca de dragon|'
    'sweet pea|wicke|wicken|lathyrus|pois de senteur|guisante de olor|'
    'hellebore|christrose|kerstroos|rose de noel|eleboro|ranunculus|'
    'ranunkel|ranonkel|renoncule|ranunculo|ranunculos|lisianthus|'
    'eustoma|alstroemeria|alstromeria|alstromerie|inkalilie|protea|'
    'proteas|magnolia|magnolias|magnolie|magnolien|hawthorn|weissdorn|'
    'meidoorn|aubepine|espino blanco|snowball bush|snowball hydrangea|'
    'schneeball|sneeuwbal|boule de neige|bola de nieve|witch hazel|'
    'zaubernuss|toverhazelaar|hamamelis|spindle tree|pfaffenhutchen|'
    'kardinaalsmuts|fusain|bonetero|flower bulbs|blumenzwiebeln|'
    'bloembollen|bulbes|bulbos|corn poppy|klatschmohn|klaproos|'
    'coquelicot|coquelicots|amapola|amapolas|poppy flower|poppies|poppy|'
    'hydrangea|hydrangeas|hortensie|hortensien|hortensia|hortensias|'
    'snowdrop|snowdrops|schneeglockchen|sneeuwklokje|sneeuwklokjes|'
    'perce neige|blute',
  ),
  PictureWords(
    ItemGlyph('🪻', 'flowers'),
    'hyacinth|hyacinths|hyazinthe|hyazinthen|hyacint|hyacinten|jacinthe|'
    'jacinthes|jacinto|jacintos|lavender|lavendel|lavande|lavanda|lilac|'
    'lilacs|flieder|sering|seringen|lilas|lilac bush|grape hyacinth|'
    'muscari|traubenhyazinthe|blauw druifje|bluebell|bluebells|'
    'hasenglockchen|wilde hyacint|jacinthe des bois|jacinto silvestre|'
    'bellflower|glockenblume|klokje|klokjes|campanule|campanula|lupin|'
    'lupine|lupinus|lupino|lupinos|delphinium|rittersporn|ridderspoor|'
    'pied d alouette|espuela de caballero|foxglove|fingerhut|'
    'vingerhoedskruid|digitale|dedalera|wisteria|glyzinie|glyzinien|'
    'blauweregen|glycine|glicinia|veronica|ehrenpreis|speedwell|'
    'ereprijs|veronique|verbena|verbenen|ijzerhard|verveine|columbine|'
    'akelei|akeleien|ancolie|aguilena|crocus|crocuses|krokus|krokusse|'
    'krokussen|azafran flor|iris|irissen|schwertlilie|lis iris|'
    'lirio iris|salvia flower|ziersalbei|globe thistle|kugeldistel|'
    'kogeldistel|echinops|cardo yesquero|catmint|katzenminze pflanze|'
    'heather|heide|heidekraut|erika|bruyere|brezo|calluna|allium|'
    'zierlauch|sierui|ail d ornement|allium ornamental|agapanthus|'
    'schmucklilie|afrikaanse lelie|agapanthe|agapanto|forget me not|'
    'vergissmeinnicht|vergeet mij niet|myosotis|nomeolvides|cornflower|'
    'kornblume|korenbloem|bleuet|aciano|gentian|enzian blume|gentiaan|'
    'gentiane|genciana|corncockle|kornrade|bolderik|nielle des bles|'
    'neguilla|fennel flower|schwarzkummel|nigella|nigelle|'
    'neguilla de damasco|soapwort|seifenkraut|zeepkruid|saponaire|'
    'saponaria|mullein|konigskerze|toorts|molene|gordolobo|goldenrod|'
    'goldrute|guldenroede|verge d or|vara de oro|yarrow|schafgarbe|'
    'duizendblad|achillee|milenrama|devil s claw|teufelskralle|'
    'duivelsklauw|griffe du diable|garra del diablo|meadowsweet|'
    'madesuss|moerasspirea|reine des pres|ulmaria|st john s wort|'
    'johanniskraut|sint janskruid|millepertuis|hiperico|'
    'ribwort plantain|spitzwegerich|smalle weegbree|plantain lanceole|'
    'llanten menor|knotweed|knoterich|duizendknoop|renouee|centinodia|'
    'bergamot|bergamotte|monarde|bergamota|eucalyptus|eukalyptus|'
    'eucalipto|calendula flower|nasturtium|kapuzinerkresse|'
    'oost indische kers|capucine|capuchina|borage flower|calamus|kalmus|'
    'kalmoes|acore|calamo',
  ),
  PictureWords(
    ItemGlyph('🪷', 'flowers'),
    'lotus|lotusblume|lotusbloem|lotos|loto|flor de loto|water lily|'
    'water lilies|seerose|seerosen|waterlelie|waterlelies|nenuphar|'
    'nenuphars|nenufar|nenufares|pond lily|teichrose',
  ),
  PictureWords(
    ItemGlyph('🪴', 'flowers'),
    'plant|plants|pflanze|pflanzen|plant nl|planten|plante|plantes|'
    'planta|plantas|houseplant|houseplants|zimmerpflanze|zimmerpflanzen|'
    'topfpflanze|topfpflanzen|kamerplant|kamerplanten|potplant|'
    'potplanten|plante d interieur|plantes d interieur|plante verte|'
    'plantes vertes|planta de interior|plantas de interior|potted plant|'
    'potted plants|fern|ferns|farn|farne|varen|varens|fougere|fougeres|'
    'helecho|helechos|ivy|efeu|klimop|lierre|hiedra|palm|palms|palme|'
    'palmen|palm nl|palmboom|palmier|palmiers|palmera|palmeras|fan palm|'
    'areca|kentia|monstera|ficus|ficus benjamina|gummibaum|rubberplant|'
    'caoutchouc|ficus elastica|calathea|calatheas|bromeliad|bromeliads|'
    'bromelie|bromelien|bromelia|bromelias|lucky bamboo|gluckbambus|'
    'glucksbambus|geluksbamboe|bambou porte bonheur|bambu de la suerte|'
    'bamboo plant|bambus|bamboe|bambou|bambu|yucca|yucca palm|dracaena|'
    'drachenbaum|drakenboom|dragonnier|dracena|sansevieria|bogenhanf|'
    'vrouwentong|langue de belle mere|lengua de suegra|zamioculcas|'
    'zz plant|pothos|efeutute|scindapsus|bonsai|bonsais|herb plant|'
    'krauterpflanze|kruidenplantje|potting soil|compost|soil|erde|'
    'blumenerde|pflanzerde|komposterde|aarde|potgrond|tuinaarde|terreau|'
    'terre|terreau universel|tierra|sustrato|tierra para macetas|turba|'
    'flower pot|flower pots|blumentopf|blumentopfe|bloempot|bloempotten|'
    'pot de fleurs|pots de fleurs|maceta|macetas|planter|ubertopf|'
    'cache pot|macetero|fertiliser|fertilizer|plant food|dunger|'
    'blumendunger|pflanzendunger|mest|plantenvoeding|kunstmest|engrais|'
    'abono|abonos|fertilizante|seeds garden|saatgut|zaadjes|'
    'graines a semer|semillas de flores|blumensamen|bloemzaden|'
    'graines de fleurs|tuinzaden|garden|garten|tuin|jardin|bottlebrush|'
    'zylinderputzer|lampenpoetser|rince bouteille plante|limpiatubos|'
    'fan palm plant|olive tree|olivenbaum|olijfboom|olivier|olivo|'
    'lemon tree|zitronenbaum|citroenboom|citronnier|limonero|'
    'christmas tree|weihnachtsbaum|tannenbaum|christbaum|kerstboom|'
    'sapin de noel|arbol de navidad|fir branches|tannenzweige|'
    'dennentakken|branches de sapin|ramas de abeto|moss|moos|mos|'
    'mousse vegetale|musgo|grass seed|rasensamen|graszaad|'
    'semences de gazon|semillas de cesped|ornamental grass|ziergras|'
    'siergras|graminees|gramineas',
  ),
  PictureWords(
    ItemGlyph('🌵', 'flowers'),
    'cactus|cacti|cactuses|kaktus|kakteen|cactussen|cactus nl|cactus fr|'
    'cactos|succulent|succulents|sukkulente|sukkulenten|vetplant|'
    'vetplanten|succulente|succulentes|plante grasse|plantes grasses|'
    'suculenta|suculentas|aloe vera plant|aloe pflanze|agave plant',
  ),
  PictureWords(
    kKindOnly,
    'oil|oils|ol|ole|speiseol|olie|olien|huile|huiles|aceite|aceites|'
    'cooking oil|vegetable oil|sunflower oil|sonnenblumenol|'
    'zonnebloemolie|huile de tournesol|aceite de girasol|rapeseed oil|'
    'canola oil|rapsol|raapzaadolie|koolzaadolie|huile de colza|'
    'aceite de colza|aceite de canola|peanut oil|erdnussol|pindaolie|'
    'arachideolie|huile d arachide|aceite de cacahuete|coconut oil|'
    'kokosol|kokosolie|huile de coco|aceite de coco|walnut oil|'
    'walnussol|walnootolie|huile de noix|aceite de nuez|'
    'pumpkin seed oil|kurbiskernol|pompoenpitolie|'
    'huile de pepins de courge|aceite de pepitas de calabaza|'
    'truffle oil|truffelolie|huile de truffe|aceite de trufa|'
    'linseed oil|flaxseed oil|leinol|lijnzaadolie|huile de lin|'
    'aceite de linaza|safflower oil|distelol|saffloerolie|'
    'huile de carthame|aceite de cartamo|frying oil|frittierol|'
    'frituurolie|huile de friture|aceite para freir|grapeseed oil|'
    'traubenkernol|druivenpitolie|huile de pepins de raisin|'
    'aceite de pepita de uva|almond oil|mandelol|amandelolie|'
    'huile d amande|aceite de almendras|hazelnut oil|haselnussol|'
    'hazelnootolie|huile de noisette|aceite de avellana|herb oil|'
    'chili oil|chiliol|baking oil|black seed oil capsules|vinegar|'
    'vinegars|essig|essige|azijn|azijnen|vinaigre|vinaigres|vinagre|'
    'vinagres|balsamic|balsamic vinegar|balsamico|balsamessig|'
    'aceto balsamico|balsamicoazijn|vinaigre balsamique|'
    'vinagre balsamico|white vinegar|wine vinegar|weinessig|wijnazijn|'
    'vinaigre de vin|vinagre de vino|apple cider vinegar|cider vinegar|'
    'apfelessig|appelazijn|vinaigre de cidre|vinagre de manzana|'
    'herb vinegar|krauteressig|kruidenazijn|sherry vinegar|'
    'tarragon vinegar|estragonessig|white balsamic vinegar|'
    'beetroot vinegar|powder|powders|pulver|poeder|poudre|poudres|polvo|'
    'polvos|protein|eiweiss pulver|sugar|sugars|zucker|suiker|sucre|'
    'azucar|brown sugar|brauner zucker|bruine suiker|basterdsuiker|'
    'cassonade|sucre roux|azucar moreno|cane sugar|rohrzucker|'
    'rietsuiker|sucre de canne|azucar de cana|powdered sugar|'
    'icing sugar|puderzucker|poedersuiker|sucre glace|azucar glas|'
    'azucar glass|vanilla sugar|vanillezucker|vanillesuiker|'
    'sucre vanille|azucar avainillado|gelling sugar|gelierzucker|'
    'geleisuiker|sucre gelifiant|azucar gelificante|pearl sugar|'
    'hagelzucker|parelsuiker|sucre perle|sweetener|susstoff|sussstoff|'
    'zoetstof|edulcorant|edulcorante|stevia|xylitol|erythritol|dextrose|'
    'traubenzucker|druivensuiker|glucose|glucose powder|glukose|'
    'fructose|fruchtzucker|vanilla|vanille|vainilla|vanilla extract|'
    'vanilleextrakt|vanille extract|extrait de vanille|'
    'extracto de vainilla|bourbon vanilla|vanilla pods|vanilleschoten|'
    'vanillestokjes|gousses de vanille|vainas de vainilla|gelatin|'
    'gelatine|gelatin sheets|blattgelatine|gelatineblaadjes|'
    'feuilles de gelatine|laminas de gelatina|agar|agar agar|pectin|'
    'pektin|pectine|pectina|food colouring|lebensmittelfarbe|kleurstof|'
    'colorant alimentaire|colorante alimentario|sprinkles|streusel|'
    'liebesperlen|zuckerstreusel|spikkels|vermicelles de sucre|'
    'fideos de colores|fondant|marzipan|marzipan raw mass|'
    'marzipan raw paste|marsepein|massepain|pate d amande|mazapan|'
    'baking flavoring|backaroma|bakaroma|arome|aroma para reposteria|'
    'meringue mix|baiser|schuimpjes|meringue|merengue|eggshell|'
    'eierschale|chou de bruxelles truffe|food|lebensmittel|voedsel|'
    'nourriture|comida|alimentos|groceries|einkauf|boodschappen|courses|'
    'compra|snacks bar|mix|mischung|melange|mezcla|other|sonstiges|'
    'overig|divers|varios|misc|stuff|zeug|spul|trucs|cosas|bag|bags|'
    'tute|tuten|tasche|tasjes|tas|sac|sacs|bolsa|bolsas|shopping bag|'
    'einkaufstasche|boodschappentas|sac de courses|bolsa de la compra|'
    'freezer bags|gefrierbeutel|diepvrieszakjes|sachets congelation|'
    'bolsas de congelacion|zip bags|zipper beutel|ziplock|ziploc|'
    'sandwich bags|brotbeutel|boterhamzakjes|sachets|bolsitas|'
    'plastic bags|plastiktuten|plastic zakjes|sacs plastique|'
    'bolsas de plastico|paper bags|papiertuten|papieren zakken|'
    'sacs en papier|bolsas de papel|tupperware|frischhaltedosen|'
    'vershouddozen|boites de conservation|tuppers|containers|bark|'
    'wings sauce|chicken seasoning|pommes|pate|spekjes|tamarind|'
    'tamarinde|tamarin|tamarindo|tamarind paste|seeds|samen|graines|'
    'graine|semillas|zaden|pitten|kerne|mohn|poppy seeds|maanzaad|'
    'graines de pavot|semillas de amapola|blaumohn',
  ),
  PictureWords(
    ItemGlyph('🌱', 'produce'),
    'brote|brotes|pousse|pousses|germe|bamboo shoots|bamboo shoot|'
    'bambusprossen|bamboescheuten|pousses de bambou|brotes de bambu',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🥐', 'bakery'),
    'cinnamon roll|cinnamon rolls|cinnamon bun|cinnamon buns|'
    'zimtschnecke|zimtschnecken|kaneelbroodje|kaneelbroodjes|'
    'roule a la cannelle|roules a la cannelle|rollo de canela|'
    'rollos de canela|kanelbulle|schnecke|schnecken|nussschnecke|'
    'nuss schnecke|escargot aux noix|caracol de nueces',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🦴', 'meat'),
    'bone|bones|soup bones|marrow bones|markknochen|suppenknochen|'
    'soepbotten|mergpijp|os a moelle|tuetano|beef bones|pork bones|'
    'lamb bones|os de boeuf|os de porc|os d agneau|huesos de res|'
    'huesos de cerdo|huesos de cordero|rinderknochen|schweineknochen|'
    'kalbsknochen|knochen|botten|hueso de tuetano',
  ),
  PictureWords(
    ItemGlyph('🌵', 'produce'),
    'prickly pear|prickly pears|kaktusfeige|kaktusfeigen|cactusvijg|'
    'figue de barbarie|figues de barbarie|higo chumbo|higos chumbos|'
    'nopal|nopales|nopal fresco',
  ),
  // Names the catalog gives in several languages that the words above read
  // as something else ("Crema batida" is no cocktail, "Pasta de espelta"
  // is pasta, "Crème caillée" no quail).
  PictureWords(
    ItemGlyph('🥛', 'dairy'),
    'crema batida|nata batida|creme caillee|clotted cream|sweet cream|'
    'plant based cream|vegetable fat cream|oat cream|crema de avena|'
    'creme d avoine|hafercreme|coffee cream|creme a cafe|crema para cafe|'
    'crema de cafe|koffieroom|kaffee sahne|light cream sweet',
  ),
  PictureWords(
    ItemGlyph('🍝', 'pantry'),
    'pasta de semola|pasta de espelta|pasta de trigo|pasta de verduras|'
    'pasta de hierbas|pasta de arroz|pasta de huevo|pasta integral',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🥩', 'meat'),
    'viande en gelee|carne en gelatina|sulze|aspic',
  ),
  PictureWords(
    ItemGlyph('🥛', 'dairy'),
    'kakaogetrank|kaffeesahneersatz|eierpunsch|ponche de huevo|'
    'mousse de lait',
  ),
  PictureWords(
    ItemGlyph('🧈', 'dairy'),
    'sweet cream butter|sour cream butter|sussrahmbutter|sauerrahmbutter',
    form: true,
  ),
  PictureWords(
      ItemGlyph('🧀', 'dairy'), 'parmesano|requeson|requeson granulado'),
  PictureWords(
    ItemGlyph('🥣', 'dairy'),
    'coconut yogurt|coconut yoghurt|kokosjoghurt|kokosyoghurt',
    form: true,
  ),
  PictureWords(ItemGlyph('🍳', 'dairy'), 'tortilla francesa'),
  PictureWords(
    ItemGlyph('🍯', 'spreads'),
    'tartinade|tartinades|pasta para untar',
    form: true,
  ),
  PictureWords(
      ItemGlyph('🥩', 'meat'), 'cola de cordero|cola de buey|ochsenschwanz'),
  PictureWords(ItemGlyph('🐟', 'fish'), 'cola de rape|rape|solla|colin'),
  PictureWords(ItemGlyph('🦑', 'fish'), 'calmar|calmars'),
  PictureWords(
      ItemGlyph('🫓', 'bakery'), 'pain naan|pan naan|pain pita|pan pita'),
  PictureWords(
    ItemGlyph('🥖', 'bakery'),
    'hefekranz|yeast wreath|couronne a la levure|corona de levadura',
  ),
  PictureWords(
    ItemGlyph('🥐', 'bakery'),
    'cuerno|cuernos|crescent|crescents|swirl|swirls|'
    'petit pain au chocolat|masa de hojaldre',
    form: true,
  ),
  PictureWords(ItemGlyph('🍪', 'snacks'), 'makrone|makronen'),
  PictureWords(ItemGlyph('🍰', 'bakery'), 'fond de gateau|fonds de gateau'),
  PictureWords(
    ItemGlyph('🥞', 'bakery'),
    'galette de pommes de terre|galettes de pommes de terre|'
    'tortitas de patata|tortita de patata',
    form: true,
  ),
  PictureWords(ItemGlyph('🍺', 'beverages'), 'bierschorle'),
  PictureWords(
    ItemGlyph('🥃', 'beverages'),
    'branntwein|hidromiel|hydromel|honigwein',
  ),
  PictureWords(ItemGlyph('☕', 'beverages'), 'cafe helado'),
  PictureWords(
    ItemGlyph('🌸', 'flowers'),
    'fleur de courgette|fleurs de courgette|flor de calabaza|'
    'flores de calabaza|flor de calabacin|zucchiniblute|kurbisblute',
  ),
  PictureWords(
    ItemGlyph('🌿', 'produce'),
    'apio de monte|fenouil vert|hinojo verde',
  ),
  PictureWords(ItemGlyph('🪻', 'flowers'), 'hierba de san juan'),
  PictureWords(ItemGlyph('🥬', 'produce'), 'pan de azucar|rosenkohlsprosse'),
  PictureWords(
    ItemGlyph('💊', 'health'),
    'tableta|tabletas',
    form: true,
  ),
  PictureWords(
      ItemGlyph('🍫', 'snacks'), 'tableta de chocolate|tabletas de chocolate'),
  PictureWords(
    ItemGlyph('🍜', 'international'),
    'udonnudeln|udon nudeln|nouilles udon|fideos udon|sobanudeln|'
    'soba nudeln|nouilles soba|fideos soba|ramennudeln|ramen nudeln|'
    'nouilles ramen|fideos ramen',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🍼', 'baby'),
    'babymilchpulver|lait maternise|lait infantile',
    form: true,
  ),
  PictureWords(
    ItemGlyph('💄', 'personal care'),
    'crayon a sourcils|crayon eye liner|crayon khol|kohl pencil|'
    'lapiz de kohl|kajal',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🧴', 'personal care'),
    'crema de ojos|crema para ojos|creme contour des yeux|tooth cream|'
    'zahncreme|kinderzahncreme|creme dentaire|crema dental|pasta dental',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🪒', 'personal care'),
    'hair removal cream|enthaarungscreme',
    form: true,
  ),
  PictureWords(ItemGlyph('🫧', 'personal care'), 'facial cleansing cream'),
  PictureWords(
    ItemGlyph('🍫', 'snacks'),
    'chocolate tablet|tablette de chocolat|tablettes de chocolat|'
    'chocolate en tableta',
    form: true,
  ),
  PictureWords(
    ItemGlyph('🌭', 'meat'),
    'cervelas|tea sausage|black pudding|pate de higado',
  ),
  // The word list's own names that nothing above reads.
  PictureWords(ItemGlyph('🍏', 'produce'), 'pommes vertes|pommes a cuire'),
  PictureWords(ItemGlyph('🥣', 'pantry'), 'cerealien|granola bar|granola bars'),
  PictureWords(ItemGlyph('🧴', 'personal care'), 'shampoing|shampoings'),
  PictureWords(ItemGlyph('🧀', 'dairy'), 'parmezaan|gruyer|gouda mi vieux'),
  PictureWords(ItemGlyph('🌾', 'pantry'), 'cuscus|maicena|boulgour|baksoda'),
  PictureWords(ItemGlyph('🌿', 'produce'), 'origan'),
  PictureWords(ItemGlyph('🌱', 'produce'), 'mastuerzo'),
  PictureWords(ItemGlyph('🥬', 'produce'), 'trevise|artisjokken|salatherzen'),
  PictureWords(ItemGlyph('🌶', 'produce'), 'chilipeper|chilipepers|gochugaru'),
  PictureWords(ItemGlyph('🧂', 'pantry'), 'chilli powder'),
  PictureWords(
    ItemGlyph('☕', 'beverages'),
    'coffee powder|coffee substitute|malt coffee|malt coffee powder',
  ),
  PictureWords(
      ItemGlyph('🧴', 'personal care'), 'hand sanitiser|hand sanitizer'),
  PictureWords(ItemGlyph('🧹', 'household'), 'washing up brush|dish brush'),
  PictureWords(ItemGlyph('🧺', 'household'), 'washing line|clothesline'),
  PictureWords(ItemGlyph('🗑', 'pet'), 'poo bags|dog poop bags'),
  PictureWords(ItemGlyph('🫜', 'produce'), 'manioc|cassave'),
  PictureWords(ItemGlyph('🥔', 'produce'), 'krieltjes'),
  PictureWords(ItemGlyph('🍖', 'meat'), 'mortadelle|parmaham|choped'),
  PictureWords(ItemGlyph('🥩', 'meat'), 'runderborst'),
  PictureWords(ItemGlyph('🧃', 'beverages'), 'bessensap'),
  PictureWords(ItemGlyph('🥜', 'pantry'), 'poudre d amandes|amandelmeel'),
  PictureWords(ItemGlyph('🍝', 'pantry'), 'noquis|espirales|lacitos'),
  PictureWords(ItemGlyph('🍟', 'frozen'), 'patatas fritas congeladas'),
  PictureWords(
    ItemGlyph('🍿', 'snacks'),
    'patatas fritas de bolsa|chips de tortilla',
  ),
  PictureWords(
    ItemGlyph('🍫', 'spreads'),
    'chocopasta|chocoladepasta|pate a tartiner au chocolat|'
    'schokocreme|hazelnootpasta',
  ),
  PictureWords(
    ItemGlyph('🍫', 'snacks'),
    'kakao pulver|poudre de cacao|polvo de cacao',
  ),
  PictureWords(
    ItemGlyph('🍗', 'meat'),
    'ground turkey|turkey mince|minced turkey|kalkoengehakt|'
    'carne picada de pavo|pavo picado',
  ),
  PictureWords(ItemGlyph('🥃', 'beverages'), 'ginebra'),
  PictureWords(ItemGlyph('🍞', 'bakery'), 'knackebrod'),
  PictureWords(
    kKindOnly,
    'butternut|butternut squash|butternutkurbis|courge butternut|'
    'calabaza cacahuete|spaghetti squash|spaghettikurbis|courge spaghetti|'
    'spaghettipompoen',
  ),
];
