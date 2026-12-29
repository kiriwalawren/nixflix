# Bazarr's languages, as GET /api/system/languages lists them
# They come from Bazarr's copy of pycountry and its own custom languages
# (load_language_in_db in bazarr/languages/get_languages.py and CustomLanguage
# in bazarr/languages/custom_lang.py), so they only change with Bazarr.
# Generated from the API with:
#   curl -H "X-API-KEY: $key" "$bazarr/api/system/languages" | jq -r 'sort_by(.name)[] |
#     "  \(.name | @json) = { code2 = \(.code2 | @json); code3 = \(.code3 | @json); };"'
# TODO: VM test that checks this against the API, like tests/vm-tests/lidarr-basic.nix.
{
  "Abkhazian" = {
    code2 = "ab";
    code3 = "abk";
  };
  "Afar" = {
    code2 = "aa";
    code3 = "aar";
  };
  "Afrikaans" = {
    code2 = "af";
    code3 = "afr";
  };
  "Akan" = {
    code2 = "ak";
    code3 = "aka";
  };
  "Albanian" = {
    code2 = "sq";
    code3 = "sqi";
  };
  "Amharic" = {
    code2 = "am";
    code3 = "amh";
  };
  "Arabic" = {
    code2 = "ar";
    code3 = "ara";
  };
  "Aragonese" = {
    code2 = "an";
    code3 = "arg";
  };
  "Armenian" = {
    code2 = "hy";
    code3 = "hye";
  };
  "Assamese" = {
    code2 = "as";
    code3 = "asm";
  };
  "Avaric" = {
    code2 = "av";
    code3 = "ava";
  };
  "Avestan" = {
    code2 = "ae";
    code3 = "ave";
  };
  "Aymara" = {
    code2 = "ay";
    code3 = "aym";
  };
  "Azerbaijani" = {
    code2 = "az";
    code3 = "aze";
  };
  "Bambara" = {
    code2 = "bm";
    code3 = "bam";
  };
  "Bashkir" = {
    code2 = "ba";
    code3 = "bak";
  };
  "Basque" = {
    code2 = "eu";
    code3 = "eus";
  };
  "Belarusian" = {
    code2 = "be";
    code3 = "bel";
  };
  "Bengali" = {
    code2 = "bn";
    code3 = "ben";
  };
  "Bislama" = {
    code2 = "bi";
    code3 = "bis";
  };
  "Bosnian" = {
    code2 = "bs";
    code3 = "bos";
  };
  "Breton" = {
    code2 = "br";
    code3 = "bre";
  };
  "Bulgarian" = {
    code2 = "bg";
    code3 = "bul";
  };
  "Burmese" = {
    code2 = "my";
    code3 = "mya";
  };
  "Catalan" = {
    code2 = "ca";
    code3 = "cat";
  };
  "Chamorro" = {
    code2 = "ch";
    code3 = "cha";
  };
  "Chechen" = {
    code2 = "ce";
    code3 = "che";
  };
  "Chichewa" = {
    code2 = "ny";
    code3 = "nya";
  };
  "Chinese Simplified" = {
    code2 = "zh";
    code3 = "zho";
  };
  "Chinese Traditional" = {
    code2 = "zt";
    code3 = "zht";
  };
  "Church Slavic" = {
    code2 = "cu";
    code3 = "chu";
  };
  "Chuvash" = {
    code2 = "cv";
    code3 = "chv";
  };
  "Cornish" = {
    code2 = "kw";
    code3 = "cor";
  };
  "Corsican" = {
    code2 = "co";
    code3 = "cos";
  };
  "Cree" = {
    code2 = "cr";
    code3 = "cre";
  };
  "Croatian" = {
    code2 = "hr";
    code3 = "hrv";
  };
  "Czech" = {
    code2 = "cs";
    code3 = "ces";
  };
  "Danish" = {
    code2 = "da";
    code3 = "dan";
  };
  "Divehi" = {
    code2 = "dv";
    code3 = "div";
  };
  "Dutch" = {
    code2 = "nl";
    code3 = "nld";
  };
  "Dzongkha" = {
    code2 = "dz";
    code3 = "dzo";
  };
  "English" = {
    code2 = "en";
    code3 = "eng";
  };
  "Esperanto" = {
    code2 = "eo";
    code3 = "epo";
  };
  "Estonian" = {
    code2 = "et";
    code3 = "est";
  };
  "Ewe" = {
    code2 = "ee";
    code3 = "ewe";
  };
  "Faroese" = {
    code2 = "fo";
    code3 = "fao";
  };
  "Fijian" = {
    code2 = "fj";
    code3 = "fij";
  };
  "Finnish" = {
    code2 = "fi";
    code3 = "fin";
  };
  "French" = {
    code2 = "fr";
    code3 = "fra";
  };
  "Fulah" = {
    code2 = "ff";
    code3 = "ful";
  };
  "Galician" = {
    code2 = "gl";
    code3 = "glg";
  };
  "Ganda" = {
    code2 = "lg";
    code3 = "lug";
  };
  "Georgian" = {
    code2 = "ka";
    code3 = "kat";
  };
  "German" = {
    code2 = "de";
    code3 = "deu";
  };
  "Greek" = {
    code2 = "el";
    code3 = "ell";
  };
  "Guarani" = {
    code2 = "gn";
    code3 = "grn";
  };
  "Gujarati" = {
    code2 = "gu";
    code3 = "guj";
  };
  "Haitian" = {
    code2 = "ht";
    code3 = "hat";
  };
  "Hausa" = {
    code2 = "ha";
    code3 = "hau";
  };
  "Hebrew" = {
    code2 = "he";
    code3 = "heb";
  };
  "Herero" = {
    code2 = "hz";
    code3 = "her";
  };
  "Hindi" = {
    code2 = "hi";
    code3 = "hin";
  };
  "Hiri Motu" = {
    code2 = "ho";
    code3 = "hmo";
  };
  "Hungarian" = {
    code2 = "hu";
    code3 = "hun";
  };
  "Icelandic" = {
    code2 = "is";
    code3 = "isl";
  };
  "Ido" = {
    code2 = "io";
    code3 = "ido";
  };
  "Igbo" = {
    code2 = "ig";
    code3 = "ibo";
  };
  "Indonesian" = {
    code2 = "id";
    code3 = "ind";
  };
  "Interlingua (International Auxiliary Language Association)" = {
    code2 = "ia";
    code3 = "ina";
  };
  "Interlingue" = {
    code2 = "ie";
    code3 = "ile";
  };
  "Inuktitut" = {
    code2 = "iu";
    code3 = "iku";
  };
  "Inupiaq" = {
    code2 = "ik";
    code3 = "ipk";
  };
  "Irish" = {
    code2 = "ga";
    code3 = "gle";
  };
  "Italian" = {
    code2 = "it";
    code3 = "ita";
  };
  "Japanese" = {
    code2 = "ja";
    code3 = "jpn";
  };
  "Javanese" = {
    code2 = "jv";
    code3 = "jav";
  };
  "Kalaallisut" = {
    code2 = "kl";
    code3 = "kal";
  };
  "Kannada" = {
    code2 = "kn";
    code3 = "kan";
  };
  "Kanuri" = {
    code2 = "kr";
    code3 = "kau";
  };
  "Kashmiri" = {
    code2 = "ks";
    code3 = "kas";
  };
  "Kazakh" = {
    code2 = "kk";
    code3 = "kaz";
  };
  "Khmer" = {
    code2 = "km";
    code3 = "khm";
  };
  "Kikuyu" = {
    code2 = "ki";
    code3 = "kik";
  };
  "Kinyarwanda" = {
    code2 = "rw";
    code3 = "kin";
  };
  "Kirghiz" = {
    code2 = "ky";
    code3 = "kir";
  };
  "Komi" = {
    code2 = "kv";
    code3 = "kom";
  };
  "Kongo" = {
    code2 = "kg";
    code3 = "kon";
  };
  "Korean" = {
    code2 = "ko";
    code3 = "kor";
  };
  "Kuanyama" = {
    code2 = "kj";
    code3 = "kua";
  };
  "Kurdish" = {
    code2 = "ku";
    code3 = "kur";
  };
  "Lao" = {
    code2 = "lo";
    code3 = "lao";
  };
  "Latin" = {
    code2 = "la";
    code3 = "lat";
  };
  "Latvian" = {
    code2 = "lv";
    code3 = "lav";
  };
  "Limburgan" = {
    code2 = "li";
    code3 = "lim";
  };
  "Lingala" = {
    code2 = "ln";
    code3 = "lin";
  };
  "Lithuanian" = {
    code2 = "lt";
    code3 = "lit";
  };
  "Luba-Katanga" = {
    code2 = "lu";
    code3 = "lub";
  };
  "Luxembourgish" = {
    code2 = "lb";
    code3 = "ltz";
  };
  "Macedonian" = {
    code2 = "mk";
    code3 = "mkd";
  };
  "Malagasy" = {
    code2 = "mg";
    code3 = "mlg";
  };
  "Malay (macrolanguage)" = {
    code2 = "ms";
    code3 = "msa";
  };
  "Malayalam" = {
    code2 = "ml";
    code3 = "mal";
  };
  "Maltese" = {
    code2 = "mt";
    code3 = "mlt";
  };
  "Manx" = {
    code2 = "gv";
    code3 = "glv";
  };
  "Maori" = {
    code2 = "mi";
    code3 = "mri";
  };
  "Marathi" = {
    code2 = "mr";
    code3 = "mar";
  };
  "Marshallese" = {
    code2 = "mh";
    code3 = "mah";
  };
  "Mongolian" = {
    code2 = "mn";
    code3 = "mon";
  };
  "Nauru" = {
    code2 = "na";
    code3 = "nau";
  };
  "Navajo" = {
    code2 = "nv";
    code3 = "nav";
  };
  "Ndonga" = {
    code2 = "ng";
    code3 = "ndo";
  };
  "Nepali (macrolanguage)" = {
    code2 = "ne";
    code3 = "nep";
  };
  "North Ndebele" = {
    code2 = "nd";
    code3 = "nde";
  };
  "Northern Sami" = {
    code2 = "se";
    code3 = "sme";
  };
  "Norwegian" = {
    code2 = "no";
    code3 = "nor";
  };
  "Norwegian Bokmål" = {
    code2 = "nb";
    code3 = "nob";
  };
  "Norwegian Nynorsk" = {
    code2 = "nn";
    code3 = "nno";
  };
  "Occitan (post 1500)" = {
    code2 = "oc";
    code3 = "oci";
  };
  "Ojibwa" = {
    code2 = "oj";
    code3 = "oji";
  };
  "Oriya (macrolanguage)" = {
    code2 = "or";
    code3 = "ori";
  };
  "Oromo" = {
    code2 = "om";
    code3 = "orm";
  };
  "Ossetian" = {
    code2 = "os";
    code3 = "oss";
  };
  "Pali" = {
    code2 = "pi";
    code3 = "pli";
  };
  "Panjabi" = {
    code2 = "pa";
    code3 = "pan";
  };
  "Persian" = {
    code2 = "fa";
    code3 = "fas";
  };
  "Polish" = {
    code2 = "pl";
    code3 = "pol";
  };
  "Portuguese" = {
    code2 = "pt";
    code3 = "por";
  };
  "Portuguese (Brazil)" = {
    code2 = "pb";
    code3 = "pob";
  };
  "Pushto" = {
    code2 = "ps";
    code3 = "pus";
  };
  "Quechua" = {
    code2 = "qu";
    code3 = "que";
  };
  "Romanian" = {
    code2 = "ro";
    code3 = "ron";
  };
  "Romansh" = {
    code2 = "rm";
    code3 = "roh";
  };
  "Rundi" = {
    code2 = "rn";
    code3 = "run";
  };
  "Russian" = {
    code2 = "ru";
    code3 = "rus";
  };
  "Samoan" = {
    code2 = "sm";
    code3 = "smo";
  };
  "Sango" = {
    code2 = "sg";
    code3 = "sag";
  };
  "Sanskrit" = {
    code2 = "sa";
    code3 = "san";
  };
  "Sardinian" = {
    code2 = "sc";
    code3 = "srd";
  };
  "Scottish Gaelic" = {
    code2 = "gd";
    code3 = "gla";
  };
  "Serbian" = {
    code2 = "sr";
    code3 = "srp";
  };
  "Serbo-Croatian" = {
    code2 = "sh";
    code3 = "hbs";
  };
  "Shona" = {
    code2 = "sn";
    code3 = "sna";
  };
  "Sichuan Yi" = {
    code2 = "ii";
    code3 = "iii";
  };
  "Sindhi" = {
    code2 = "sd";
    code3 = "snd";
  };
  "Sinhala" = {
    code2 = "si";
    code3 = "sin";
  };
  "Slovak" = {
    code2 = "sk";
    code3 = "slk";
  };
  "Slovenian" = {
    code2 = "sl";
    code3 = "slv";
  };
  "Somali" = {
    code2 = "so";
    code3 = "som";
  };
  "South Ndebele" = {
    code2 = "nr";
    code3 = "nbl";
  };
  "Southern Sotho" = {
    code2 = "st";
    code3 = "sot";
  };
  "Spanish" = {
    code2 = "es";
    code3 = "spa";
  };
  "Spanish (Latino)" = {
    code2 = "ea";
    code3 = "spl";
  };
  "Sundanese" = {
    code2 = "su";
    code3 = "sun";
  };
  "Swahili (macrolanguage)" = {
    code2 = "sw";
    code3 = "swa";
  };
  "Swati" = {
    code2 = "ss";
    code3 = "ssw";
  };
  "Swedish" = {
    code2 = "sv";
    code3 = "swe";
  };
  "Tagalog" = {
    code2 = "tl";
    code3 = "tgl";
  };
  "Tahitian" = {
    code2 = "ty";
    code3 = "tah";
  };
  "Tajik" = {
    code2 = "tg";
    code3 = "tgk";
  };
  "Tamil" = {
    code2 = "ta";
    code3 = "tam";
  };
  "Tatar" = {
    code2 = "tt";
    code3 = "tat";
  };
  "Telugu" = {
    code2 = "te";
    code3 = "tel";
  };
  "Thai" = {
    code2 = "th";
    code3 = "tha";
  };
  "Tibetan" = {
    code2 = "bo";
    code3 = "bod";
  };
  "Tigrinya" = {
    code2 = "ti";
    code3 = "tir";
  };
  "Tonga (Tonga Islands)" = {
    code2 = "to";
    code3 = "ton";
  };
  "Tsonga" = {
    code2 = "ts";
    code3 = "tso";
  };
  "Tswana" = {
    code2 = "tn";
    code3 = "tsn";
  };
  "Turkish" = {
    code2 = "tr";
    code3 = "tur";
  };
  "Turkmen" = {
    code2 = "tk";
    code3 = "tuk";
  };
  "Twi" = {
    code2 = "tw";
    code3 = "twi";
  };
  "Uighur" = {
    code2 = "ug";
    code3 = "uig";
  };
  "Ukrainian" = {
    code2 = "uk";
    code3 = "ukr";
  };
  "Urdu" = {
    code2 = "ur";
    code3 = "urd";
  };
  "Uzbek" = {
    code2 = "uz";
    code3 = "uzb";
  };
  "Venda" = {
    code2 = "ve";
    code3 = "ven";
  };
  "Vietnamese" = {
    code2 = "vi";
    code3 = "vie";
  };
  "Volapük" = {
    code2 = "vo";
    code3 = "vol";
  };
  "Walloon" = {
    code2 = "wa";
    code3 = "wln";
  };
  "Welsh" = {
    code2 = "cy";
    code3 = "cym";
  };
  "Western Frisian" = {
    code2 = "fy";
    code3 = "fry";
  };
  "Wolof" = {
    code2 = "wo";
    code3 = "wol";
  };
  "Xhosa" = {
    code2 = "xh";
    code3 = "xho";
  };
  "Yiddish" = {
    code2 = "yi";
    code3 = "yid";
  };
  "Yoruba" = {
    code2 = "yo";
    code3 = "yor";
  };
  "Zhuang" = {
    code2 = "za";
    code3 = "zha";
  };
  "Zulu" = {
    code2 = "zu";
    code3 = "zul";
  };
}
