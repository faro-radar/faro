//! Deterministic natural-language capture parser (Italian and English).
//!
//! `"Fibra Fastweb 24,90€ sale a 39,90€ 15 novembre preavviso 30gg"` becomes a
//! structured [`ParsedCapture`] plus positional [`TokenSpan`]s (UTF-16 offsets,
//! directly usable by Dart and JavaScript strings) that light up as chips while
//! the user types. No regex engine, no model, no allocation-heavy pipeline: a
//! single tokenizer and a handful of linear passes, well under a millisecond.

use std::collections::{HashMap, HashSet};
use std::sync::OnceLock;

use chrono::{Datelike, NaiveDate};
use serde::{Deserialize, Serialize};

use crate::domain::dates::{add_days, add_months, end_of_month, format_short_it, ymd};
use crate::domain::money::{format_money_en, format_money_it};
use crate::domain::{Category, ItemDraft, MAX_AMOUNT_CENTS, PackFlag, RecurrenceType};

/// Inputs are truncated to this many characters (keeps latency bounded).
pub const MAX_INPUT_CHARS: usize = 400;

/// What a highlighted span means.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SpanKind {
    Amount,
    PromoAmount,
    DueDate,
    PurchaseDate,
    Notice,
    Warranty,
    ReturnWindow,
    Trial,
    Recurrence,
    Category,
    Provider,
    Pack,
}

/// Detected input language.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Lang {
    It,
    En,
}

/// A recognized fragment of the input, in UTF-16 code units `[start, end)`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TokenSpan {
    pub start: usize,
    pub end: usize,
    pub kind: SpanKind,
    pub label: String,
}

/// A value the parser filled in from real-world rules rather than from the text.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Inference {
    pub field: String,
    pub label: String,
}

/// Structured result of a capture.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ParsedCapture {
    pub input: String,
    pub language: Lang,
    pub title: Option<String>,
    pub provider: Option<String>,
    pub category: Option<Category>,
    pub amount_cents: Option<i64>,
    pub currency: String,
    pub post_promo_amount_cents: Option<i64>,
    pub is_promo_cliff: bool,
    pub due_date: Option<NaiveDate>,
    pub purchase_date: Option<NaiveDate>,
    pub notice_period_days: Option<u32>,
    pub warranty_months: Option<u32>,
    pub return_window_days: Option<u32>,
    pub is_trial: bool,
    pub trial_days: Option<u32>,
    pub recurrence_type: Option<RecurrenceType>,
    pub recurrence_interval_days: Option<u32>,
    pub pack_flags: Vec<PackFlag>,
    pub spans: Vec<TokenSpan>,
    pub inferences: Vec<Inference>,
    /// 0.0..=1.0, how complete the capture is.
    pub confidence: f32,
}

impl ParsedCapture {
    /// Converts the capture into an item draft; `None` without a usable due date.
    pub fn to_draft(&self, space_id: i64) -> Option<ItemDraft> {
        let due = self.due_date?;
        let category = self.category.unwrap_or(Category::Custom);
        let title = self
            .title
            .clone()
            .or_else(|| self.provider.clone())
            .unwrap_or_else(|| category.label_it().to_owned());
        let mut draft = ItemDraft::new(space_id, title, category, due);
        draft.provider = self.provider.clone();
        draft.purchase_date = self
            .purchase_date
            .filter(|p| *p <= due || self.return_window_days.is_some())
            // A trial of N days ending on `due` started N days before.
            .or_else(|| {
                self.trial_days
                    .map(|days| add_days(due, -i64::from(days)))
                    .filter(|start| *start < due)
            });
        draft.notice_period_days = self
            .notice_period_days
            .unwrap_or_else(|| category.default_notice_days());
        draft.return_window_days = self.return_window_days;
        draft.warranty_months = self.warranty_months;
        draft.recurrence_type = self.recurrence_type.unwrap_or(RecurrenceType::None);
        draft.recurrence_interval_days = self.recurrence_interval_days;
        draft.amount_cents = self.amount_cents;
        draft.currency = self.currency.clone();
        draft.is_promo_cliff = self.is_promo_cliff && self.post_promo_amount_cents.is_some();
        draft.post_promo_amount_cents = self.post_promo_amount_cents;
        draft.pack_flags = self.pack_flags.clone();
        Some(draft)
    }
}

// ---------------------------------------------------------------------------
// Tokenizer
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum TokKind {
    Word,
    Number,
    Symbol,
}

#[derive(Debug, Clone)]
struct Tok {
    kind: TokKind,
    start: usize,
    end: usize,
    norm: String,
}

fn fold_char(c: char) -> char {
    match c {
        'à' | 'á' | 'â' | 'ä' | 'ã' | 'å' => 'a',
        'è' | 'é' | 'ê' | 'ë' => 'e',
        'ì' | 'í' | 'î' | 'ï' => 'i',
        'ò' | 'ó' | 'ô' | 'ö' | 'õ' => 'o',
        'ù' | 'ú' | 'û' | 'ü' => 'u',
        'ç' => 'c',
        'ñ' => 'n',
        other => other,
    }
}

/// Lowercases and strips the accents that matter for Italian matching.
pub fn normalize(text: &str) -> String {
    text.chars()
        .flat_map(char::to_lowercase)
        .map(fold_char)
        .collect()
}

fn tokenize(input: &str) -> Vec<Tok> {
    let chars: Vec<(usize, char)> = input.char_indices().collect();
    let byte_at = |idx: usize| chars.get(idx).map_or(input.len(), |(b, _)| *b);
    let mut toks = Vec::new();
    let mut i = 0;
    while i < chars.len() {
        let (start, c) = chars[i];
        if c.is_alphabetic() {
            let mut j = i + 1;
            while j < chars.len() && chars[j].1.is_alphanumeric() {
                j += 1;
            }
            let end = byte_at(j);
            toks.push(Tok {
                kind: TokKind::Word,
                start,
                end,
                norm: normalize(&input[start..end]),
            });
            i = j;
        } else if c.is_ascii_digit() {
            let mut j = i + 1;
            while j < chars.len() {
                let ch = chars[j].1;
                if ch.is_ascii_digit() {
                    j += 1;
                } else if matches!(ch, '.' | ',' | '/' | '-')
                    && chars.get(j + 1).is_some_and(|(_, n)| n.is_ascii_digit())
                {
                    j += 2;
                } else {
                    break;
                }
            }
            let end = byte_at(j);
            toks.push(Tok {
                kind: TokKind::Number,
                start,
                end,
                norm: input[start..end].to_owned(),
            });
            i = j;
        } else if matches!(c, '€' | '$' | '£' | '/' | '-' | '+' | '→' | '>') {
            let end = byte_at(i + 1);
            toks.push(Tok {
                kind: TokKind::Symbol,
                start,
                end,
                norm: c.to_string(),
            });
            i += 1;
        } else {
            i += 1;
        }
    }
    toks
}

fn utf16_offset(input: &str, byte: usize) -> usize {
    input[..byte.min(input.len())]
        .chars()
        .map(char::len_utf16)
        .sum()
}

// ---------------------------------------------------------------------------
// Vocabulary
// ---------------------------------------------------------------------------

const NOTICE_WORDS: &[&str] = &["preavviso", "notice", "avviso"];
const REMIND_WORDS: &[&str] = &[
    "avvisami",
    "ricordami",
    "avvisa",
    "ricorda",
    "remind",
    "alert",
    "notify",
];
const BEFORE_WORDS: &[&str] = &["prima", "before", "ahead", "early", "earlier", "anticipo"];
const WARRANTY_WORDS: &[&str] = &[
    "garanzia",
    "warranty",
    "guarantee",
    "garantito",
    "garantita",
];
const RETURN_WORDS: &[&str] = &[
    "reso",
    "resi",
    "recesso",
    "return",
    "returns",
    "refund",
    "rimborso",
    "restituzione",
];
const TRIAL_WORDS: &[&str] = &["prova", "trial", "demo"];
const PROMO_MARKERS: &[&str] = &[
    "sale",
    "salira",
    "passa",
    "passera",
    "aumenta",
    "aumentera",
    "diventa",
    "diventera",
    "poi",
    "dopo",
    "quindi",
    "then",
    "rises",
    "goes",
    "increases",
    "jumps",
    "becomes",
    "after",
    "afterwards",
    "thereafter",
    "rincara",
    "rincaro",
];
const PURCHASE_MARKERS: &[&str] = &[
    "preso",
    "presa",
    "presi",
    "prese",
    "bought",
    "purchased",
    "ordered",
    "received",
    "acquisto",
    "scontrino",
    "receipt",
    "comprato",
    "comprata",
    "comprate",
    "comprati",
    "acquistato",
    "acquistata",
    "acquistate",
    "acquistati",
    "ordinato",
    "ordinata",
    "ricevuto",
    "ricevuta",
];
const DUE_MARKERS: &[&str] = &[
    "scade", "scadono", "scadenza", "scadra", "rinnovo", "rinnova", "expires", "expire", "expiry",
    "expiring", "due", "renews", "renewal", "ends", "entro", "termina", "finisce", "fino", "until",
    "deadline", "valido", "valida", "valid", "by",
];
const PRICE_WORDS: &[&str] = &[
    "costa", "costo", "prezzo", "paghi", "pago", "canone", "price", "costs", "cost", "for", "a",
    "da", "at", "fee",
];
const TITLE_STOP_WORDS: &[&str] = &[
    "scade",
    "scadono",
    "scadenza",
    "scadra",
    "rinnovo",
    "rinnova",
    "comprato",
    "comprata",
    "comprate",
    "comprati",
    "acquistato",
    "acquistata",
    "acquistate",
    "acquistati",
    "preso",
    "presa",
    "preavviso",
    "garanzia",
    "reso",
    "recesso",
    "entro",
    "il",
    "lo",
    "la",
    "dal",
    "dalla",
    "al",
    "alla",
    "da",
    "sale",
    "passa",
    "aumenta",
    "diventa",
    "poi",
    "dopo",
    "tra",
    "fra",
    "ogni",
    "oggi",
    "domani",
    "costa",
    "costo",
    "prezzo",
    "expires",
    "expiring",
    "expiry",
    "renews",
    "renewal",
    "due",
    "bought",
    "purchased",
    "on",
    "by",
    "from",
    "then",
    "every",
    "today",
    "tomorrow",
    "notice",
    "warranty",
    "return",
    "ends",
    "end",
    "costs",
    "cost",
    "price",
    "at",
    "termina",
    "finisce",
    "avvisami",
    "ricordami",
    "remind",
    "ordinato",
    "until",
    "fino",
    "with",
    "con",
    "in",
];
const LEADING_ARTICLES: &[&str] = &[
    "il", "lo", "la", "i", "gli", "le", "l", "un", "una", "uno", "the", "my", "mio", "mia", "miei",
    "mie",
];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Unit {
    Day,
    Week,
    Month,
    Year,
}

impl Unit {
    fn parse(word: &str) -> Option<Self> {
        match word {
            "g" | "gg" | "giorno" | "giorni" | "d" | "day" | "days" | "dd" => Some(Unit::Day),
            "settimana" | "settimane" | "sett" | "week" | "weeks" | "wk" | "wks" => {
                Some(Unit::Week)
            }
            "mese" | "mesi" | "month" | "months" | "mo" | "mos" | "mth" => Some(Unit::Month),
            "anno" | "anni" | "year" | "years" | "yr" | "yrs" => Some(Unit::Year),
            _ => None,
        }
    }

    fn days(self, n: i64) -> i64 {
        match self {
            Unit::Day => n,
            Unit::Week => n * 7,
            Unit::Month => n * 30,
            Unit::Year => n * 365,
        }
    }

    fn months(self, n: i64) -> Option<i64> {
        match self {
            Unit::Month => Some(n),
            Unit::Year => Some(n * 12),
            _ => None,
        }
    }

    fn add_to(self, date: NaiveDate, n: i64) -> NaiveDate {
        match self {
            Unit::Day => add_days(date, n),
            Unit::Week => add_days(date, n * 7),
            Unit::Month => add_months(date, i32::try_from(n).unwrap_or(i32::MAX)),
            Unit::Year => add_months(date, i32::try_from(n * 12).unwrap_or(i32::MAX)),
        }
    }
}

fn word_number(word: &str) -> Option<i64> {
    Some(match word {
        "un" | "uno" | "una" | "one" => 1,
        "due" | "two" => 2,
        "tre" | "three" => 3,
        "quattro" | "four" => 4,
        "cinque" | "five" => 5,
        "sei" | "six" => 6,
        "sette" | "seven" => 7,
        "otto" | "eight" => 8,
        "nove" | "nine" => 9,
        "dieci" | "ten" => 10,
        "dodici" | "twelve" => 12,
        "quindici" | "fifteen" => 15,
        "venti" | "twenty" => 20,
        "trenta" | "thirty" => 30,
        "sessanta" | "sixty" => 60,
        "novanta" | "ninety" => 90,
        _ => return None,
    })
}

fn month_from_word(word: &str) -> Option<u32> {
    Some(match word {
        "gennaio" | "gen" | "january" | "jan" => 1,
        "febbraio" | "feb" | "february" => 2,
        "marzo" | "mar" | "march" => 3,
        "aprile" | "apr" | "april" => 4,
        "maggio" | "mag" | "may" => 5,
        "giugno" | "giu" | "june" | "jun" => 6,
        "luglio" | "lug" | "july" | "jul" => 7,
        "agosto" | "ago" | "august" | "aug" => 8,
        "settembre" | "set" | "september" | "sep" | "sept" => 9,
        "ottobre" | "ott" | "october" | "oct" => 10,
        "novembre" | "nov" | "november" => 11,
        "dicembre" | "dic" | "december" | "dec" => 12,
        _ => return None,
    })
}

/// A keyword rule: real-world defaults attached to words.
struct Rule {
    keys: &'static [&'static str],
    category: Category,
    weight: u8,
    notice: Option<u32>,
    recurrence: Option<RecurrenceType>,
    pack: Option<PackFlag>,
    note_it: &'static str,
    note_en: &'static str,
}

const RULES: &[Rule] = &[
    Rule {
        keys: &["passaporto", "passport"],
        category: Category::IdentityDocument,
        weight: 6,
        notice: Some(180),
        recurrence: None,
        pack: Some(PackFlag::Travel),
        note_it: "regola dei 6 mesi di validità residua per l'estero",
        note_en: "6-month remaining validity rule abroad",
    },
    Rule {
        keys: &["visto", "visa", "esta"],
        category: Category::IdentityDocument,
        weight: 5,
        notice: Some(60),
        recurrence: None,
        pack: Some(PackFlag::Travel),
        note_it: "tempi medi di rilascio del visto",
        note_en: "average visa processing time",
    },
    Rule {
        keys: &[
            "carta d identita",
            "carta di identita",
            "carta identita",
            "cie",
            "identity card",
            "id card",
        ],
        category: Category::IdentityDocument,
        weight: 6,
        notice: Some(90),
        recurrence: None,
        pack: Some(PackFlag::Travel),
        note_it: "appuntamento in Comune per la CIE",
        note_en: "municipal appointment for the ID card",
    },
    Rule {
        keys: &[
            "patente",
            "driving licence",
            "driving license",
            "driver license",
        ],
        category: Category::IdentityDocument,
        weight: 5,
        notice: Some(90),
        recurrence: None,
        pack: None,
        note_it: "visita medica per il rinnovo",
        note_en: "medical check for renewal",
    },
    Rule {
        keys: &["tessera sanitaria", "health card"],
        category: Category::IdentityDocument,
        weight: 6,
        notice: Some(30),
        recurrence: None,
        pack: Some(PackFlag::Emergency),
        note_it: "serve per farmaci e pronto soccorso",
        note_en: "needed for prescriptions and ER",
    },
    Rule {
        keys: &["permesso di soggiorno", "residence permit"],
        category: Category::IdentityDocument,
        weight: 6,
        notice: Some(90),
        recurrence: None,
        pack: None,
        note_it: "rinnovo richiesto prima della scadenza",
        note_en: "renewal must start before expiry",
    },
    Rule {
        keys: &["garanzia", "warranty", "guarantee"],
        category: Category::WarrantyReturn,
        weight: 5,
        notice: Some(30),
        recurrence: None,
        pack: None,
        note_it: "avviso 30 giorni prima della fine garanzia",
        note_en: "30-day heads-up before warranty ends",
    },
    Rule {
        keys: &[
            "prova d acquisto",
            "prova di acquisto",
            "scontrino",
            "receipt",
            "fattura",
            "invoice",
        ],
        category: Category::WarrantyReturn,
        weight: 3,
        notice: Some(30),
        recurrence: None,
        pack: None,
        note_it: "prova d'acquisto per la garanzia legale",
        note_en: "proof of purchase for the warranty",
    },
    Rule {
        keys: &[
            "cuffie",
            "headphones",
            "earbuds",
            "auricolari",
            "tv",
            "televisore",
            "smartphone",
            "iphone",
            "laptop",
            "notebook",
            "macbook",
            "tablet",
            "ipad",
            "lavatrice",
            "lavastoviglie",
            "frigorifero",
            "frigo",
            "forno",
            "aspirapolvere",
            "robot",
            "elettrodomestico",
            "console",
            "playstation",
            "ps5",
            "xbox",
            "fotocamera",
            "smartwatch",
            "orologio",
            "monitor",
            "stampante",
            "printer",
            "bici",
            "bicicletta",
            "monopattino",
            "drone",
            "kindle",
        ],
        category: Category::WarrantyReturn,
        weight: 2,
        notice: Some(30),
        recurrence: None,
        pack: None,
        note_it: "garanzia legale di conformità 24 mesi",
        note_en: "24-month legal conformity warranty",
    },
    Rule {
        keys: &[
            "prova gratuita",
            "periodo di prova",
            "free trial",
            "prova gratis",
            "trial",
            "prova",
        ],
        category: Category::SubscriptionTrial,
        weight: 6,
        notice: Some(2),
        recurrence: Some(RecurrenceType::Monthly),
        pack: None,
        note_it: "disdici 48 ore prima della fine della prova",
        note_en: "cancel 48 hours before the trial ends",
    },
    Rule {
        keys: &[
            "abbonamento",
            "subscription",
            "streaming",
            "netflix",
            "spotify",
            "disney",
            "dazn",
            "prime video",
            "amazon prime",
            "now tv",
            "youtube premium",
            "icloud",
            "apple music",
            "apple tv",
            "chatgpt",
            "canva",
            "dropbox",
            "notion",
            "adobe",
            "creative cloud",
            "microsoft 365",
            "office 365",
            "game pass",
            "playstation plus",
            "audible",
            "kindle unlimited",
            "paramount",
            "crunchyroll",
        ],
        category: Category::SubscriptionTrial,
        weight: 3,
        notice: Some(3),
        recurrence: Some(RecurrenceType::Monthly),
        pack: None,
        note_it: "rinnovo automatico: disdici qualche giorno prima",
        note_en: "auto-renews: cancel a few days before",
    },
    Rule {
        keys: &["palestra", "gym", "piscina", "fitness"],
        category: Category::SubscriptionTrial,
        weight: 4,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Annual),
        pack: None,
        note_it: "molte palestre chiedono 30 giorni di preavviso",
        note_en: "gyms often require 30 days' notice",
    },
    Rule {
        keys: &["dominio", "domain", "hosting", "certificato ssl"],
        category: Category::SubscriptionTrial,
        weight: 4,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Annual),
        pack: None,
        note_it: "un dominio scaduto può essere perso",
        note_en: "an expired domain can be lost",
    },
    Rule {
        keys: &["antivirus", "licenza"],
        category: Category::SubscriptionTrial,
        weight: 3,
        notice: Some(14),
        recurrence: Some(RecurrenceType::Annual),
        pack: None,
        note_it: "rinnovo automatico annuale",
        note_en: "yearly auto-renewal",
    },
    Rule {
        keys: &[
            "fibra",
            "fiber",
            "fibre",
            "adsl",
            "internet",
            "wifi",
            "modem",
            "linea fissa",
            "fttc",
            "ftth",
        ],
        category: Category::ContractPromo,
        weight: 5,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Monthly),
        pack: None,
        note_it: "recesso telefonia: preavviso massimo 30 giorni",
        note_en: "telecom withdrawal: up to 30 days' notice",
    },
    Rule {
        keys: &[
            "luce",
            "gas",
            "energia",
            "elettricita",
            "electricity",
            "bolletta",
            "energy",
        ],
        category: Category::ContractPromo,
        weight: 5,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Monthly),
        pack: None,
        note_it: "fine prezzo bloccato: confronta le offerte",
        note_en: "price lock ending: compare offers",
    },
    Rule {
        keys: &[
            "sim",
            "telefonia",
            "piano tariffario",
            "tariffa",
            "offerta",
            "promo",
            "promozione",
            "contratto",
            "contract",
            "operatore",
        ],
        category: Category::ContractPromo,
        weight: 3,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Monthly),
        pack: None,
        note_it: "variazioni di prezzo: diritto di recesso",
        note_en: "price changes: right to withdraw",
    },
    Rule {
        keys: &["affitto", "rent", "locazione", "lease"],
        category: Category::ContractPromo,
        weight: 5,
        notice: Some(180),
        recurrence: Some(RecurrenceType::Monthly),
        pack: None,
        note_it: "disdetta della locazione con 6 mesi di preavviso",
        note_en: "lease termination with 6 months' notice",
    },
    Rule {
        keys: &["mutuo", "mortgage", "finanziamento", "prestito", "loan"],
        category: Category::ContractPromo,
        weight: 4,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Monthly),
        pack: None,
        note_it: "valuta surroga o rinegoziazione",
        note_en: "consider refinancing",
    },
    Rule {
        keys: &[
            "carta di credito",
            "credit card",
            "carta prepagata",
            "bancomat",
        ],
        category: Category::ContractPromo,
        weight: 5,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Annual),
        pack: Some(PackFlag::Emergency),
        note_it: "numero di blocco a portata di mano",
        note_en: "keep the block number at hand",
    },
    Rule {
        keys: &[
            "rca",
            "assicurazione auto",
            "car insurance",
            "polizza auto",
            "kasko",
            "assicurazione moto",
        ],
        category: Category::VehicleAsset,
        weight: 6,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Annual),
        pack: Some(PackFlag::Emergency),
        note_it: "niente tacito rinnovo, 15 giorni di tolleranza",
        note_en: "no tacit renewal, 15-day grace period",
    },
    Rule {
        keys: &["bollo", "road tax"],
        category: Category::VehicleAsset,
        weight: 6,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Annual),
        pack: None,
        note_it: "pagamento entro la fine del mese successivo",
        note_en: "pay by the end of the following month",
    },
    Rule {
        keys: &["revisione", "mot", "inspection"],
        category: Category::VehicleAsset,
        weight: 6,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Biennial),
        pack: None,
        note_it: "revisione ogni 2 anni",
        note_en: "inspection every 2 years",
    },
    Rule {
        keys: &[
            "tagliando",
            "cambio gomme",
            "gomme",
            "pneumatici",
            "tyres",
            "tires",
            "service auto",
        ],
        category: Category::VehicleAsset,
        weight: 5,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Annual),
        pack: None,
        note_it: "prenota l'officina per tempo",
        note_en: "book the workshop early",
    },
    Rule {
        keys: &[
            "auto",
            "macchina",
            "car",
            "moto",
            "scooter",
            "motorbike",
            "motorcycle",
            "veicolo",
            "vehicle",
        ],
        category: Category::VehicleAsset,
        weight: 2,
        notice: Some(30),
        recurrence: None,
        pack: None,
        note_it: "scadenza del veicolo",
        note_en: "vehicle deadline",
    },
    Rule {
        keys: &[
            "revisione caldaia",
            "manutenzione caldaia",
            "controllo caldaia",
            "caldaia",
            "boiler",
            "controllo fumi",
            "bollino blu",
            "bollino",
        ],
        category: Category::HomeMaintenance,
        weight: 6,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Annual),
        pack: None,
        note_it: "controllo obbligatorio dell'impianto termico",
        note_en: "mandatory heating system check",
    },
    Rule {
        keys: &[
            "condizionatore",
            "climatizzatore",
            "aria condizionata",
            "filtri",
            "filtro",
            "air conditioner",
            "filter",
        ],
        category: Category::HomeMaintenance,
        weight: 5,
        notice: Some(14),
        recurrence: Some(RecurrenceType::Annual),
        pack: None,
        note_it: "pulizia filtri prima della stagione",
        note_en: "clean filters before the season",
    },
    Rule {
        keys: &[
            "assicurazione casa",
            "home insurance",
            "polizza casa",
            "polizza abitazione",
        ],
        category: Category::HomeMaintenance,
        weight: 6,
        notice: Some(60),
        recurrence: Some(RecurrenceType::Annual),
        pack: Some(PackFlag::Emergency),
        note_it: "confronta il premio prima del rinnovo",
        note_en: "compare premiums before renewal",
    },
    Rule {
        keys: &[
            "manutenzione",
            "maintenance",
            "estintore",
            "depuratore",
            "canna fumaria",
            "camino",
            "condominio",
        ],
        category: Category::HomeMaintenance,
        weight: 4,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Annual),
        pack: None,
        note_it: "manutenzione periodica della casa",
        note_en: "periodic home maintenance",
    },
    Rule {
        keys: &["assicurazione", "insurance", "polizza", "policy"],
        category: Category::ContractPromo,
        weight: 2,
        notice: Some(30),
        recurrence: Some(RecurrenceType::Annual),
        pack: Some(PackFlag::Emergency),
        note_it: "chiedi un preventivo prima del rinnovo",
        note_en: "ask for a quote before renewal",
    },
    Rule {
        keys: &["dentista", "dentist", "igiene dentale", "pulizia denti"],
        category: Category::HealthRecurring,
        weight: 6,
        notice: Some(14),
        recurrence: Some(RecurrenceType::Semiannual),
        pack: None,
        note_it: "controllo semestrale consigliato",
        note_en: "six-monthly check-up recommended",
    },
    Rule {
        keys: &[
            "visita",
            "checkup",
            "controllo",
            "oculista",
            "dermatologo",
            "cardiologo",
            "analisi",
            "esami",
            "pediatra",
            "ginecologo",
            "medico",
        ],
        category: Category::HealthRecurring,
        weight: 3,
        notice: Some(14),
        recurrence: Some(RecurrenceType::Annual),
        pack: None,
        note_it: "prenota con anticipo",
        note_en: "book in advance",
    },
    Rule {
        keys: &[
            "farmaco",
            "farmaci",
            "medicina",
            "medicine",
            "ricetta",
            "prescription",
            "terapia",
            "pillole",
        ],
        category: Category::HealthRecurring,
        weight: 5,
        notice: Some(7),
        recurrence: Some(RecurrenceType::Monthly),
        pack: Some(PackFlag::Emergency),
        note_it: "ricetta da rinnovare prima di finire le scorte",
        note_en: "renew before running out",
    },
    Rule {
        keys: &["vaccino", "vaccine", "richiamo", "booster"],
        category: Category::HealthRecurring,
        weight: 5,
        notice: Some(30),
        recurrence: None,
        pack: None,
        note_it: "richiamo programmato",
        note_en: "scheduled booster",
    },
];

const PROVIDERS: &[(&str, &str)] = &[
    ("fastweb", "Fastweb"),
    ("tim", "TIM"),
    ("vodafone", "Vodafone"),
    ("windtre", "WindTre"),
    ("wind", "WindTre"),
    ("iliad", "Iliad"),
    ("tiscali", "Tiscali"),
    ("eolo", "Eolo"),
    ("kena", "Kena"),
    ("postemobile", "PosteMobile"),
    ("enel", "Enel"),
    ("plenitude", "Eni Plenitude"),
    ("eni", "Eni Plenitude"),
    ("a2a", "A2A"),
    ("edison", "Edison"),
    ("hera", "Hera"),
    ("iren", "Iren"),
    ("sorgenia", "Sorgenia"),
    ("acea", "Acea"),
    ("octopus", "Octopus Energy"),
    ("illumia", "Illumia"),
    ("netflix", "Netflix"),
    ("spotify", "Spotify"),
    ("disney", "Disney+"),
    ("dazn", "DAZN"),
    ("sky", "Sky"),
    ("amazon", "Amazon"),
    ("apple", "Apple"),
    ("icloud", "Apple"),
    ("google", "Google"),
    ("youtube", "YouTube"),
    ("adobe", "Adobe"),
    ("microsoft", "Microsoft"),
    ("dropbox", "Dropbox"),
    ("notion", "Notion"),
    ("chatgpt", "OpenAI"),
    ("openai", "OpenAI"),
    ("canva", "Canva"),
    ("audible", "Audible"),
    ("paramount", "Paramount+"),
    ("crunchyroll", "Crunchyroll"),
    ("sony", "Sony"),
    ("samsung", "Samsung"),
    ("lg", "LG"),
    ("dyson", "Dyson"),
    ("bosch", "Bosch"),
    ("philips", "Philips"),
    ("xiaomi", "Xiaomi"),
    ("huawei", "Huawei"),
    ("lenovo", "Lenovo"),
    ("dell", "Dell"),
    ("asus", "ASUS"),
    ("nintendo", "Nintendo"),
    ("miele", "Miele"),
    ("whirlpool", "Whirlpool"),
    ("delonghi", "De'Longhi"),
    ("generali", "Generali"),
    ("unipol", "UnipolSai"),
    ("unipolsai", "UnipolSai"),
    ("allianz", "Allianz"),
    ("axa", "AXA"),
    ("zurich", "Zurich"),
    ("verti", "Verti"),
    ("genertel", "Genertel"),
    ("conte", "Conte.it"),
    ("mediaworld", "MediaWorld"),
    ("unieuro", "Unieuro"),
    ("euronics", "Euronics"),
    ("ikea", "IKEA"),
    ("zalando", "Zalando"),
    ("decathlon", "Decathlon"),
    ("technogym", "Technogym"),
    ("mcfit", "McFIT"),
    ("telepass", "Telepass"),
    ("intesa", "Intesa Sanpaolo"),
    ("unicredit", "UniCredit"),
    ("fineco", "Fineco"),
    ("revolut", "Revolut"),
    ("n26", "N26"),
    ("paypal", "PayPal"),
    ("trenitalia", "Trenitalia"),
    ("italo", "Italo"),
    ("ryanair", "Ryanair"),
    ("aruba", "Aruba"),
    ("register", "Register.it"),
    ("kaspersky", "Kaspersky"),
    ("norton", "Norton"),
];

const PROVIDER_BIGRAMS: &[(&str, &str, &str)] = &[
    ("virgin", "active", "Virgin Active"),
    ("now", "tv", "NOW"),
    ("ho", "mobile", "ho. Mobile"),
    ("very", "mobile", "Very Mobile"),
    ("open", "fiber", "Open Fiber"),
    ("ita", "airways", "ITA Airways"),
    ("poste", "italiane", "Poste Italiane"),
    ("prima", "assicurazioni", "Prima Assicurazioni"),
];

/// A (possibly multi-word) rule key, pre-split once.
struct RuleKey {
    parts: Vec<&'static str>,
    rule: usize,
}

/// Rule keys indexed by their first word: built once, then O(1) per token.
fn rule_index() -> &'static HashMap<&'static str, Vec<RuleKey>> {
    static INDEX: OnceLock<HashMap<&'static str, Vec<RuleKey>>> = OnceLock::new();
    INDEX.get_or_init(|| {
        let mut index: HashMap<&'static str, Vec<RuleKey>> = HashMap::new();
        for (rule, r) in RULES.iter().enumerate() {
            for key in r.keys {
                let parts: Vec<&'static str> = key.split(' ').collect();
                index
                    .entry(parts[0])
                    .or_default()
                    .push(RuleKey { parts, rule });
            }
        }
        index
    })
}

/// Every single word used by a rule key (for the provider heuristic).
fn keyword_words() -> &'static HashSet<&'static str> {
    static WORDS: OnceLock<HashSet<&'static str>> = OnceLock::new();
    WORDS.get_or_init(|| {
        RULES
            .iter()
            .flat_map(|r| r.keys.iter().flat_map(|k| k.split(' ')))
            .collect()
    })
}

// ---------------------------------------------------------------------------
// Parser
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum DateRole {
    Due,
    Purchase,
}

#[derive(Debug, Clone, Copy)]
enum DateValue {
    Exact(NaiveDate),
    /// Day and month without a year: resolved by role (next or previous occurrence).
    DayMonth {
        day: u32,
        month: u32,
    },
}

#[derive(Debug, Clone, Copy)]
struct DateHit {
    from: usize,
    to: usize,
    value: DateValue,
    role: DateRole,
    marked_due: bool,
}

struct Parser<'a> {
    input: &'a str,
    today: NaiveDate,
    toks: Vec<Tok>,
    /// Token consumed by a value span (amount, date, duration, recurrence).
    used: Vec<bool>,
    /// Token covered by any span (keeps spans non-overlapping).
    covered: Vec<bool>,
    spans: Vec<(usize, usize, SpanKind, String)>,
    lang: Lang,
    out: ParsedCapture,
    date_hits: Vec<DateHit>,
}

/// Parses free text into a structured capture. `today` anchors relative dates.
pub fn parse_smart_input(text: &str, today: NaiveDate) -> ParsedCapture {
    let truncated: String = text.chars().take(MAX_INPUT_CHARS).collect();
    let mut parser = Parser::new(&truncated, today);
    parser.run();
    parser.finish()
}

impl<'a> Parser<'a> {
    fn new(input: &'a str, today: NaiveDate) -> Self {
        let toks = tokenize(input);
        let len = toks.len();
        let lang = detect_language(&toks);
        Self {
            input,
            today,
            used: vec![false; len],
            covered: vec![false; len],
            toks,
            spans: Vec::new(),
            lang,
            out: ParsedCapture {
                input: input.to_owned(),
                language: lang,
                title: None,
                provider: None,
                category: None,
                amount_cents: None,
                currency: "EUR".to_owned(),
                post_promo_amount_cents: None,
                is_promo_cliff: false,
                due_date: None,
                purchase_date: None,
                notice_period_days: None,
                warranty_months: None,
                return_window_days: None,
                is_trial: false,
                trial_days: None,
                recurrence_type: None,
                recurrence_interval_days: None,
                pack_flags: Vec::new(),
                spans: Vec::new(),
                inferences: Vec::new(),
                confidence: 0.0,
            },
            date_hits: Vec::new(),
        }
    }

    fn tr(&self, it: &str, en: &str) -> String {
        match self.lang {
            Lang::It => it.to_owned(),
            Lang::En => en.to_owned(),
        }
    }

    fn money(&self, cents: i64, currency: &str) -> String {
        match self.lang {
            Lang::It => format_money_it(cents, currency),
            Lang::En => format_money_en(cents, currency),
        }
    }

    fn date_label(&self, date: NaiveDate) -> String {
        match self.lang {
            Lang::It => format_short_it(date),
            Lang::En => date.format("%-d %b %Y").to_string(),
        }
    }

    // -- token accessors ----------------------------------------------------

    fn word(&self, i: usize) -> Option<&str> {
        self.toks
            .get(i)
            .filter(|t| t.kind == TokKind::Word)
            .map(|t| t.norm.as_str())
    }

    fn sym(&self, i: usize) -> Option<&str> {
        self.toks
            .get(i)
            .filter(|t| t.kind == TokKind::Symbol)
            .map(|t| t.norm.as_str())
    }

    fn number_raw(&self, i: usize) -> Option<&str> {
        self.toks
            .get(i)
            .filter(|t| t.kind == TokKind::Number)
            .map(|t| t.norm.as_str())
    }

    fn is_word(&self, i: usize, set: &[&str]) -> bool {
        self.word(i).is_some_and(|w| set.contains(&w))
    }

    fn free(&self, i: usize) -> bool {
        i < self.used.len() && !self.used[i]
    }

    fn int(&self, i: usize) -> Option<i64> {
        let raw = self.number_raw(i)?;
        if raw.len() > 6 || !raw.chars().all(|c| c.is_ascii_digit()) {
            return None;
        }
        raw.parse().ok()
    }

    fn small_number(&self, i: usize) -> Option<i64> {
        self.int(i).or_else(|| self.word(i).and_then(word_number))
    }

    /// `N unit` or `N-unit` starting at `i`; returns (value, unit, last index).
    fn duration(&self, i: usize) -> Option<(i64, Unit, usize)> {
        if !self.free(i) {
            return None;
        }
        let n = self.small_number(i)?;
        if !(1..=3650).contains(&n) {
            return None;
        }
        if let Some(unit) = self.word(i + 1).and_then(Unit::parse)
            && self.free(i + 1)
        {
            return Some((n, unit, i + 1));
        }
        if self.sym(i + 1) == Some("-")
            && let Some(unit) = self.word(i + 2).and_then(Unit::parse)
            && self.free(i + 2)
        {
            return Some((n, unit, i + 2));
        }
        None
    }

    /// Skips up to `max_fillers` filler words from `pos`, then reads a duration.
    fn duration_after(
        &self,
        pos: usize,
        fillers: &[&str],
        max_fillers: usize,
    ) -> Option<(i64, Unit, usize)> {
        let mut p = pos;
        for _ in 0..=max_fillers {
            if let Some(found) = self.duration(p) {
                return Some(found);
            }
            if self.is_word(p, fillers) || self.word(p) == Some(":") {
                p += 1;
            } else {
                return None;
            }
        }
        None
    }

    fn mark(&mut self, from: usize, to: usize, kind: SpanKind, label: String, consume: bool) {
        let to = to.min(self.toks.len().saturating_sub(1));
        if from > to || (from..=to).any(|k| self.covered[k]) {
            return;
        }
        for k in from..=to {
            self.covered[k] = true;
            if consume {
                self.used[k] = true;
            }
        }
        self.spans
            .push((self.toks[from].start, self.toks[to].end, kind, label));
    }

    fn consume(&mut self, from: usize, to: usize) {
        for k in from..=to.min(self.used.len().saturating_sub(1)) {
            self.used[k] = true;
        }
    }

    // -- passes -----------------------------------------------------------------

    fn run(&mut self) {
        self.pass_keyword_durations();
        self.pass_amounts();
        self.pass_dates();
        self.pass_recurrence();
        self.pass_rules();
        self.pass_providers();
        self.extract_title();
    }

    fn pass_keyword_durations(&mut self) {
        let n = self.toks.len();
        let mut i = 0;
        while i < n {
            if !self.free(i) {
                i += 1;
                continue;
            }
            // keyword first: "preavviso 30gg", "garanzia 24 mesi", "reso entro 14 giorni"
            if self.is_word(i, NOTICE_WORDS)
                && let Some((v, unit, end)) =
                    self.duration_after(i + 1, &["di", "of", "del", "minimo", "almeno"], 2)
            {
                let days = unit.days(v);
                self.set_notice(days, i, end);
                i = end + 1;
                continue;
            }
            if self.is_word(i, REMIND_WORDS)
                && let Some((v, unit, end)) = self.duration_after(i + 1, &["me", "mi", "di"], 1)
            {
                let mut last = end;
                if self.is_word(end + 1, BEFORE_WORDS) {
                    last = end + 1;
                }
                self.set_notice(unit.days(v), i, last);
                i = last + 1;
                continue;
            }
            if self.is_word(i, WARRANTY_WORDS)
                && let Some((v, unit, end)) = self.duration_after(
                    i + 1,
                    &["di", "of", "legale", "estesa", "extended", "for", "per"],
                    2,
                )
                && let Some(months) = unit.months(v)
            {
                self.set_warranty(months, i, end);
                i = end + 1;
                continue;
            }
            if self.is_word(i, RETURN_WORDS)
                && let Some((v, unit, end)) = self.duration_after(
                    i + 1,
                    &[
                        "entro",
                        "in",
                        "within",
                        "di",
                        "of",
                        "possibile",
                        "gratuito",
                        "free",
                        "gratis",
                        "per",
                        "window",
                    ],
                    2,
                )
                && unit != Unit::Year
            {
                self.set_return(unit.days(v), i, end);
                i = end + 1;
                continue;
            }
            let proof_of_purchase = self.word(i) == Some("prova")
                && self.is_word(i + 1, &["d", "di"])
                && self.is_word(i + 2, &["acquisto"]);
            if self.is_word(i, TRIAL_WORDS) && !proof_of_purchase {
                self.out.is_trial = true;
                // a duration within the next 4 tokens belongs to the trial
                let mut found = None;
                for k in i + 1..=(i + 4).min(n.saturating_sub(1)) {
                    if let Some(hit) = self.duration(k) {
                        found = Some((k, hit));
                        break;
                    }
                }
                if let Some((k, (v, unit, end))) = found {
                    let days = unit.days(v);
                    self.out.trial_days = u32::try_from(days).ok();
                    let label = self.tr(&format!("Prova {days} gg"), &format!("Trial {days} d"));
                    self.mark(k, end, SpanKind::Trial, label, true);
                    i += 1;
                    continue;
                }
            }
            // value first: "30gg di preavviso", "6 mesi prima", "24 mesi di garanzia"
            if let Some((v, unit, end)) = self.duration(i) {
                let mut j = end + 1;
                while self.is_word(
                    j,
                    &[
                        "di", "of", "the", "per", "il", "for", "to", "free", "gratuita", "gratis",
                        "della", "del",
                    ],
                ) && j <= end + 2
                {
                    j += 1;
                }
                if self.is_word(j, NOTICE_WORDS) || self.is_word(end + 1, BEFORE_WORDS) {
                    let last = if self.is_word(j, NOTICE_WORDS) {
                        j
                    } else {
                        end + 1
                    };
                    self.set_notice(unit.days(v), i, last);
                    i = last + 1;
                    continue;
                }
                if self.is_word(j, WARRANTY_WORDS)
                    && let Some(months) = unit.months(v)
                {
                    self.set_warranty(months, i, j);
                    i = j + 1;
                    continue;
                }
                if self.is_word(j, RETURN_WORDS) && unit != Unit::Year {
                    self.set_return(unit.days(v), i, j);
                    i = j + 1;
                    continue;
                }
                if self.is_word(j, TRIAL_WORDS) {
                    self.out.is_trial = true;
                    let days = unit.days(v);
                    self.out.trial_days = u32::try_from(days).ok();
                    let label = self.tr(&format!("Prova {days} gg"), &format!("Trial {days} d"));
                    self.mark(i, j, SpanKind::Trial, label, true);
                    i = j + 1;
                    continue;
                }
            }
            i += 1;
        }
    }

    fn set_notice(&mut self, days: i64, from: usize, to: usize) {
        if self.out.notice_period_days.is_some() {
            return;
        }
        let days = days.clamp(0, 3650);
        self.out.notice_period_days = u32::try_from(days).ok();
        let label = self.tr(&format!("Preavviso {days} gg"), &format!("Notice {days} d"));
        self.mark(from, to, SpanKind::Notice, label, true);
    }

    fn set_warranty(&mut self, months: i64, from: usize, to: usize) {
        if self.out.warranty_months.is_some() {
            return;
        }
        let months = months.clamp(1, 240);
        self.out.warranty_months = u32::try_from(months).ok();
        let label = self.tr(
            &format!("Garanzia {months} mesi"),
            &format!("Warranty {months} mo"),
        );
        self.mark(from, to, SpanKind::Warranty, label, true);
    }

    fn set_return(&mut self, days: i64, from: usize, to: usize) {
        if self.out.return_window_days.is_some() {
            return;
        }
        let days = days.clamp(1, 365);
        self.out.return_window_days = u32::try_from(days).ok();
        let label = self.tr(&format!("Reso {days} gg"), &format!("Return {days} d"));
        self.mark(from, to, SpanKind::ReturnWindow, label, true);
    }

    fn currency_symbol_at(&self, i: usize) -> Option<&'static str> {
        match self.sym(i)? {
            "€" => Some("EUR"),
            "$" => Some("USD"),
            "£" => Some("GBP"),
            _ => None,
        }
    }

    fn currency_word_at(&self, i: usize) -> Option<&'static str> {
        match self.word(i)? {
            "euro" | "eur" | "euros" => Some("EUR"),
            "dollari" | "dollars" | "dollar" | "usd" => Some("USD"),
            "sterline" | "pounds" | "gbp" => Some("GBP"),
            "chf" | "franchi" => Some("CHF"),
            _ => None,
        }
    }

    fn pass_amounts(&mut self) {
        let n = self.toks.len();
        let mut i = 0;
        while i < n {
            if !self.free(i) {
                i += 1;
                continue;
            }
            let mut found: Option<(usize, usize, i64, &'static str)> = None;
            if let Some(cur) = self
                .currency_symbol_at(i)
                .or_else(|| self.currency_word_at(i))
                && self.free(i + 1)
                && let Some(cents) = self.number_raw(i + 1).and_then(parse_amount)
            {
                found = Some((i, i + 1, cents, cur));
            } else if let Some(cents) = self.number_raw(i).and_then(parse_amount) {
                if let Some(cur) = self
                    .currency_symbol_at(i + 1)
                    .or_else(|| self.currency_word_at(i + 1))
                    .filter(|_| self.free(i + 1))
                {
                    found = Some((i, i + 1, cents, cur));
                } else if self.is_bare_amount(i) {
                    found = Some((i, i, cents, "EUR"));
                }
            }
            let Some((from, to, cents, currency)) = found else {
                i += 1;
                continue;
            };
            // Promo marker in the 3 tokens before ("sale a 39,90€", "poi 24€").
            let marker = (1..=3)
                .filter_map(|k| from.checked_sub(k))
                .take_while(|&j| self.free(j))
                .find(|&j| {
                    self.is_word(j, PROMO_MARKERS) || matches!(self.sym(j), Some("→") | Some(">"))
                });
            let already_has_amount = self.out.amount_cents.is_some();
            if let Some(m) = marker.filter(|_| self.out.post_promo_amount_cents.is_none()) {
                self.out.post_promo_amount_cents = Some(cents);
                self.out.is_promo_cliff = true;
                if !already_has_amount {
                    self.out.currency = currency.to_owned();
                }
                let label = format!("{} {}", self.tr("Poi", "Then"), self.money(cents, currency));
                self.mark(m, to, SpanKind::PromoAmount, label, true);
            } else if !already_has_amount {
                self.out.amount_cents = Some(cents);
                self.out.currency = currency.to_owned();
                let label = self.money(cents, currency);
                self.mark(from, to, SpanKind::Amount, label, true);
            } else if self.out.post_promo_amount_cents.is_none()
                && self.is_word(from.wrapping_sub(1), &["a", "to"])
            {
                // "da 24,90 a 39,90"
                self.out.post_promo_amount_cents = Some(cents);
                self.out.is_promo_cliff = true;
                let label = format!("{} {}", self.tr("Poi", "Then"), self.money(cents, currency));
                self.mark(from - 1, to, SpanKind::PromoAmount, label, true);
            } else {
                self.consume(from, to);
            }
            i = to + 1;
        }
    }

    /// A number without currency counts as money only when it clearly looks like a price.
    fn is_bare_amount(&self, i: usize) -> bool {
        let Some(raw) = self.number_raw(i) else {
            return false;
        };
        let comma_decimal = raw.matches(',').count() == 1
            && !raw.contains('.')
            && raw.rsplit(',').next().is_some_and(|f| f.len() == 2);
        let dot_decimal = raw.matches('.').count() == 1
            && !raw.contains(',')
            && raw.rsplit('.').next().is_some_and(|f| f.len() == 2);
        let price_context = (1..=2)
            .filter_map(|k| i.checked_sub(k))
            .any(|j| self.is_word(j, PRICE_WORDS) || self.is_word(j, PROMO_MARKERS));
        let followed_by_unit = self.word(i + 1).and_then(Unit::parse).is_some()
            || self.word(i + 1).and_then(month_from_word).is_some();
        !followed_by_unit && (comma_decimal || (dot_decimal && price_context))
    }

    fn pass_dates(&mut self) {
        let n = self.toks.len();
        let mut i = 0;
        while i < n {
            if !self.free(i) {
                i += 1;
                continue;
            }
            if let Some((value, to)) = self.read_date(i) {
                self.push_date(i, to, value);
                i = to + 1;
                continue;
            }
            i += 1;
        }
        self.resolve_dates();
    }

    /// Recognizes a date starting at `i`; returns its value and last token index.
    fn read_date(&self, i: usize) -> Option<(DateValue, usize)> {
        let today = self.today;
        // numeric: 12/03/2028, 2027-08-18, 15.11.2027, 15/11
        if let Some(raw) = self.number_raw(i)
            && let Some(value) = parse_numeric_date(raw)
        {
            return Some((value, i));
        }
        // keywords
        if let Some(w) = self.word(i) {
            let offset = match w {
                "oggi" | "today" | "stasera" | "tonight" => Some(0),
                "domani" | "tomorrow" => Some(1),
                "dopodomani" => Some(2),
                "ieri" | "yesterday" => Some(-1),
                _ => None,
            };
            if let Some(days) = offset {
                return Some((DateValue::Exact(add_days(today, days)), i));
            }
            // relative: "tra 7 giorni", "in 2 weeks", "entro 3 mesi"
            if matches!(w, "tra" | "fra" | "in" | "entro" | "within")
                && let Some((v, unit, end)) = self.duration(i + 1)
            {
                return Some((DateValue::Exact(unit.add_to(today, v)), end));
            }
            if w == "in"
                && self.is_word(i + 1, &["a", "an", "one"])
                && let Some(unit) = self.word(i + 2).and_then(Unit::parse)
            {
                return Some((DateValue::Exact(unit.add_to(today, 1)), i + 2));
            }
            // "next week", "prossima settimana", "settimana prossima"
            let next_unit = if matches!(w, "next" | "prossima" | "prossimo") {
                self.word(i + 1).and_then(Unit::parse).map(|u| (u, i + 1))
            } else if let Some(u) = Unit::parse(w) {
                self.is_word(i + 1, &["prossima", "prossimo"])
                    .then_some((u, i + 1))
            } else {
                None
            };
            if let Some((unit, end)) = next_unit {
                return Some((DateValue::Exact(unit.add_to(today, 1)), end));
            }
            // "fine mese" / "end of month"
            if (w == "fine" && self.is_word(i + 1, &["mese"]))
                || (w == "end"
                    && self.is_word(i + 1, &["of"])
                    && self.is_word(i + 2, &["month", "the"]))
            {
                let end = if w == "fine" {
                    i + 1
                } else if self.is_word(i + 2, &["the"]) {
                    i + 3
                } else {
                    i + 2
                };
                return Some((DateValue::Exact(end_of_month(today)), end));
            }
            // "novembre 15, 2027", "nov 15", "novembre 2027"
            if let Some(month) = month_from_word(w) {
                if let Some(day) = self.int(i + 1).filter(|d| (1..=31).contains(d)) {
                    let mut end = i + 1;
                    if self.word(end + 1).is_some_and(is_ordinal_suffix) {
                        end += 1;
                    }
                    if let Some(year) = self.int(end + 1).filter(|y| (1900..=2200).contains(y)) {
                        let date = ymd(year as i32, month, day as u32)?;
                        return Some((DateValue::Exact(date), end + 1));
                    }
                    return Some((
                        DateValue::DayMonth {
                            day: day as u32,
                            month,
                        },
                        end,
                    ));
                }
                if let Some(year) = self.int(i + 1).filter(|y| (1900..=2200).contains(y)) {
                    let first = ymd(year as i32, month, 1)?;
                    return Some((DateValue::Exact(end_of_month(first)), i + 1));
                }
            }
        }
        // "15 novembre [2027]", "15th of November", "1° marzo"
        if let Some(day) = self.int(i).filter(|d| (1..=31).contains(d)) {
            let mut j = i + 1;
            if self.word(j).is_some_and(is_ordinal_suffix) {
                j += 1;
            }
            if self.is_word(j, &["di", "of"]) {
                j += 1;
            }
            if let Some(month) = self.word(j).and_then(month_from_word) {
                if let Some(year) = self.int(j + 1).filter(|y| (1900..=2200).contains(y)) {
                    let date = ymd(year as i32, month, day as u32)?;
                    return Some((DateValue::Exact(date), j + 1));
                }
                return Some((
                    DateValue::DayMonth {
                        day: day as u32,
                        month,
                    },
                    j,
                ));
            }
        }
        None
    }

    fn push_date(&mut self, from: usize, to: usize, value: DateValue) {
        let window = |k: usize| from.checked_sub(k);
        let purchase_before = (1..=3)
            .filter_map(window)
            .any(|j| self.is_word(j, PURCHASE_MARKERS));
        let purchase_after = self.is_word(to + 1, PURCHASE_MARKERS);
        let marked_due = (1..=3)
            .filter_map(window)
            .any(|j| self.is_word(j, DUE_MARKERS));
        let role = if (purchase_before || purchase_after) && !marked_due {
            DateRole::Purchase
        } else {
            DateRole::Due
        };
        self.consume(from, to);
        self.date_hits.push(DateHit {
            from,
            to,
            value,
            role,
            marked_due,
        });
    }

    fn resolve_dates(&mut self) {
        let today = self.today;
        let hits = std::mem::take(&mut self.date_hits);
        let resolve = |hit: &DateHit| -> Option<NaiveDate> {
            match hit.value {
                DateValue::Exact(d) => Some(d),
                DateValue::DayMonth { day, month } => match hit.role {
                    DateRole::Due => next_occurrence(today, month, day),
                    DateRole::Purchase => previous_occurrence(today, month, day),
                },
            }
        };
        let due_hit = hits
            .iter()
            .filter(|h| h.role == DateRole::Due)
            .max_by_key(|h| (h.marked_due, std::cmp::Reverse(h.from)))
            .copied();
        let purchase_hit = hits.iter().find(|h| h.role == DateRole::Purchase).copied();
        if let Some(hit) = purchase_hit
            && let Some(date) = resolve(&hit)
        {
            self.out.purchase_date = Some(date);
            let label = format!(
                "{} {}",
                self.tr("Acquisto", "Bought"),
                self.date_label(date)
            );
            self.mark_span_only(hit.from, hit.to, SpanKind::PurchaseDate, label);
        }
        if let Some(hit) = due_hit
            && let Some(date) = resolve(&hit)
        {
            self.out.due_date = Some(date);
            let label = format!("{} {}", self.tr("Scadenza", "Due"), self.date_label(date));
            self.mark_span_only(hit.from, hit.to, SpanKind::DueDate, label);
        }
        self.date_hits = hits;
    }

    /// Adds a span on tokens that are already consumed.
    fn mark_span_only(&mut self, from: usize, to: usize, kind: SpanKind, label: String) {
        if from > to || to >= self.toks.len() || (from..=to).any(|k| self.covered[k]) {
            return;
        }
        for k in from..=to {
            self.covered[k] = true;
        }
        self.spans
            .push((self.toks[from].start, self.toks[to].end, kind, label));
    }

    fn pass_recurrence(&mut self) {
        let n = self.toks.len();
        // Anchored monthly dates first: "ogni 15 del mese", "il 15 di ogni mese",
        // "every 15th of the month" (they also provide the next due date).
        for i in 0..n {
            if !self.free(i) {
                continue;
            }
            if let Some((day, end)) = self.monthly_anchor(i) {
                let date = next_day_of_month(self.today, day);
                self.out.recurrence_type = Some(RecurrenceType::Monthly);
                if self.out.due_date.is_none() {
                    self.out.due_date = date;
                }
                let label = self.tr(
                    &format!("Ogni {day} del mese"),
                    &format!("Every {day} of the month"),
                );
                self.mark(i, end, SpanKind::Recurrence, label, true);
                break;
            }
        }
        for i in 0..n {
            if self.out.recurrence_type.is_some() {
                break;
            }
            if !self.free(i) {
                continue;
            }
            // "ogni 3 mesi", "every 10 days"
            if self.is_word(i, &["ogni", "every", "each"])
                && let Some((v, unit, end)) = self.duration(i + 1)
            {
                let (rt, interval) = recurrence_from_interval(v, unit);
                self.set_recurrence(rt, interval, i, end);
                continue;
            }
            let single = self.word(i).and_then(|w| match w {
                "mensile" | "mensili" | "mensilmente" | "monthly" => Some(RecurrenceType::Monthly),
                "trimestrale" | "trimestrali" | "quarterly" => Some(RecurrenceType::Quarterly),
                "semestrale" | "semestrali" | "semiannual" | "biannual" => {
                    Some(RecurrenceType::Semiannual)
                }
                "annuale" | "annuali" | "annuo" | "annua" | "annualmente" | "annually"
                | "yearly" | "annual" => Some(RecurrenceType::Annual),
                "biennale" | "biennial" => Some(RecurrenceType::Biennial),
                _ => None,
            });
            if let Some(rt) = single {
                self.set_recurrence(rt, None, i, i);
                continue;
            }
            if matches!(self.word(i), Some("settimanale" | "weekly")) {
                self.set_recurrence(RecurrenceType::CustomDays, Some(7), i, i);
                continue;
            }
            // "/mese", "al mese", "per month", "all'anno", "ogni anno", "a year"
            let lead = self.sym(i) == Some("/")
                || self.is_word(
                    i,
                    &["al", "a", "per", "each", "every", "ogni", "all", "l", "an"],
                );
            if lead
                && let Some(unit) = self.word(i + 1).and_then(Unit::parse)
                && self.free(i + 1)
            {
                let rt = match unit {
                    Unit::Month => RecurrenceType::Monthly,
                    Unit::Year => RecurrenceType::Annual,
                    Unit::Week => RecurrenceType::CustomDays,
                    Unit::Day => continue,
                };
                let interval = (unit == Unit::Week).then_some(7);
                self.set_recurrence(rt, interval, i, i + 1);
            }
        }
    }

    fn monthly_anchor(&self, i: usize) -> Option<(u32, usize)> {
        // ogni|every N [suffix] (del|di|of) [the] (mese|month)
        if self.is_word(i, &["ogni", "every", "each"]) {
            let day = self.int(i + 1).filter(|d| (1..=31).contains(d))?;
            let mut j = i + 2;
            if self.word(j).is_some_and(is_ordinal_suffix) {
                j += 1;
            }
            if self.is_word(j, &["del", "di", "of"]) {
                j += 1;
                if self.is_word(j, &["the"]) {
                    j += 1;
                }
                if self.is_word(j, &["mese", "month"]) {
                    return Some((day as u32, j));
                }
            }
            return None;
        }
        // il|on [the] N [suffix] (di|of) (ogni|every|each) (mese|month)
        if self.is_word(i, &["il", "on"]) {
            let mut j = i + 1;
            if self.is_word(j, &["the"]) {
                j += 1;
            }
            let day = self.int(j).filter(|d| (1..=31).contains(d))?;
            j += 1;
            if self.word(j).is_some_and(is_ordinal_suffix) {
                j += 1;
            }
            if self.is_word(j, &["di", "of"])
                && self.is_word(j + 1, &["ogni", "every", "each"])
                && self.is_word(j + 2, &["mese", "month"])
            {
                return Some((day as u32, j + 2));
            }
        }
        None
    }

    fn set_recurrence(
        &mut self,
        rt: RecurrenceType,
        interval: Option<u32>,
        from: usize,
        to: usize,
    ) {
        self.out.recurrence_type = Some(rt);
        self.out.recurrence_interval_days = interval;
        let label = match (rt, interval) {
            (RecurrenceType::CustomDays, Some(d)) => {
                self.tr(&format!("Ogni {d} giorni"), &format!("Every {d} days"))
            }
            _ => self.tr(rt.label_it(), recurrence_label_en(rt)),
        };
        self.mark(from, to, SpanKind::Recurrence, label, true);
    }

    fn pass_rules(&mut self) {
        let n = self.toks.len();
        let mut scores = [0u32; 8];
        let mut best_rule: Option<(&'static Rule, u8)> = None;
        let mut i = 0;
        while i < n {
            let mut matched: Option<(&'static Rule, usize)> = None;
            if let Some(candidates) = self.word(i).and_then(|w| rule_index().get(w)) {
                for key in candidates {
                    let rule = &RULES[key.rule];
                    if key
                        .parts
                        .iter()
                        .enumerate()
                        .all(|(k, p)| self.word(i + k) == Some(*p))
                    {
                        let len = key.parts.len();
                        let better = match matched {
                            None => true,
                            Some((prev, prev_len)) => {
                                len > prev_len || (len == prev_len && rule.weight > prev.weight)
                            }
                        };
                        if better {
                            matched = Some((rule, len));
                        }
                    }
                }
            }
            let Some((rule, len)) = matched else {
                i += 1;
                continue;
            };
            scores[category_index(rule.category)] += u32::from(rule.weight);
            if best_rule.is_none_or(|(_, w)| rule.weight > w) {
                best_rule = Some((rule, rule.weight));
            }
            if let Some(pack) = rule.pack
                && !self.out.pack_flags.contains(&pack)
            {
                self.out.pack_flags.push(pack);
            }
            if rule.keys.contains(&"trial") {
                self.out.is_trial = true;
            }
            let label = match self.lang {
                Lang::It => rule.category.label_it().to_owned(),
                Lang::En => rule.category.label_en().to_owned(),
            };
            let label = match rule.pack {
                Some(PackFlag::Travel) => format!("{label} · Travel Pack"),
                Some(PackFlag::Emergency) => format!("{label} · Emergency Pack"),
                None => label,
            };
            let kind = if rule.pack.is_some() {
                SpanKind::Pack
            } else {
                SpanKind::Category
            };
            if (i..i + len).all(|k| !self.covered[k])
                && !self
                    .spans
                    .iter()
                    .any(|s| s.2 == kind && kind == SpanKind::Category)
            {
                self.mark(i, i + len - 1, kind, label, false);
            }
            i += len;
        }
        // Signals from values.
        if self.out.warranty_months.is_some() || self.out.return_window_days.is_some() {
            scores[category_index(Category::WarrantyReturn)] += 5;
        }
        if self.out.is_trial {
            scores[category_index(Category::SubscriptionTrial)] += 6;
        }
        if self.out.is_promo_cliff && !self.out.is_trial {
            scores[category_index(Category::ContractPromo)] += 2;
        }
        let (best_idx, best_score) = scores
            .iter()
            .enumerate()
            .max_by_key(|(idx, s)| (**s, std::cmp::Reverse(*idx)))
            .map(|(idx, s)| (idx, *s))
            .unwrap_or((7, 0));
        if best_score > 0 {
            self.out.category = Some(Category::ALL[best_idx]);
        }
        let category = self.out.category;
        // Notice inference from the strongest matching rule of the winning category.
        if self.out.notice_period_days.is_none() {
            let matching_rule = best_rule
                .map(|(r, _)| r)
                .filter(|r| Some(r.category) == category);
            let inferred: Option<(u32, Option<&'static Rule>)> = matching_rule
                .and_then(|r| r.notice.map(|n| (n, Some(r))))
                .or_else(|| category.map(|c| (c.default_notice_days(), None)));
            if let Some((days, rule)) = inferred {
                let days = if self.out.is_trial { 2 } else { days };
                self.out.notice_period_days = Some(days);
                let note = if let Some(rule) = rule.filter(|_| !self.out.is_trial) {
                    match self.lang {
                        Lang::It => rule.note_it,
                        Lang::En => rule.note_en,
                    }
                } else if self.out.is_trial {
                    match self.lang {
                        Lang::It => "disdici 48 ore prima della fine della prova",
                        Lang::En => "cancel 48 hours before the trial ends",
                    }
                } else {
                    ""
                };
                let label = if note.is_empty() {
                    self.tr(&format!("Preavviso {days} gg"), &format!("Notice {days} d"))
                } else {
                    self.tr(
                        &format!("Preavviso {days} gg · {note}"),
                        &format!("Notice {days} d · {note}"),
                    )
                };
                self.out.inferences.push(Inference {
                    field: "noticePeriodDays".to_owned(),
                    label,
                });
            }
        }
        // Recurrence inference.
        if self.out.recurrence_type.is_none()
            && let Some((rule, _)) = best_rule.filter(|(r, _)| Some(r.category) == category)
            && let Some(rt) = rule.recurrence
            && (self.out.amount_cents.is_some()
                || self.out.post_promo_amount_cents.is_some()
                || rule.category != Category::SubscriptionTrial
                || self.out.is_trial)
        {
            self.out.recurrence_type = Some(rt);
            let label = self.tr(
                &format!("Ricorrenza {}", rt.label_it().to_lowercase()),
                &format!("{} recurrence", recurrence_label_en(rt)),
            );
            self.out.inferences.push(Inference {
                field: "recurrenceType".to_owned(),
                label,
            });
        }
    }

    fn pass_providers(&mut self) {
        let n = self.toks.len();
        for i in 0..n {
            if self.out.provider.is_some() {
                break;
            }
            if let Some((_, _, name)) = PROVIDER_BIGRAMS
                .iter()
                .find(|(a, b, _)| self.word(i) == Some(*a) && self.word(i + 1) == Some(*b))
            {
                self.out.provider = Some((*name).to_owned());
                self.mark(i, i + 1, SpanKind::Provider, (*name).to_owned(), false);
                break;
            }
            if let Some(w) = self.word(i)
                && let Some((_, name)) = PROVIDERS.iter().find(|(k, _)| *k == w)
            {
                self.out.provider = Some((*name).to_owned());
                let mut end = i;
                if *name == "Disney+" && self.sym(i + 1) == Some("+") {
                    end = i + 1;
                }
                self.mark(i, end, SpanKind::Provider, (*name).to_owned(), false);
            }
        }
    }

    fn extract_title(&mut self) {
        let n = self.toks.len();
        let mut first = 0;
        while first < n
            && self.is_word(first, LEADING_ARTICLES)
            && first + 1 < n
            && self.word(first + 1).is_some()
        {
            first += 1;
        }
        let mut last: Option<usize> = None;
        let mut k = first;
        while k < n {
            if self.used[k] {
                break;
            }
            if k > first && self.is_word(k, TITLE_STOP_WORDS) {
                break;
            }
            if self.toks[k].kind == TokKind::Symbol
                && self.sym(k) != Some("+")
                && self.sym(k) != Some("-")
            {
                break;
            }
            last = Some(k);
            k += 1;
        }
        if let Some(last) = last {
            let raw = self.input[self.toks[first].start..self.toks[last].end]
                .trim_matches(|c: char| c.is_whitespace() || matches!(c, '-' | ',' | ':' | ';'));
            if !raw.is_empty() {
                let clipped: String = raw.chars().take(60).collect();
                let mut chars = clipped.chars();
                let title = match chars.next() {
                    Some(c) => c.to_uppercase().collect::<String>() + chars.as_str(),
                    None => String::new(),
                };
                self.out.title = Some(title);
            }
        }
        // Heuristic provider: a capitalized non-keyword word inside the title.
        let person_category = matches!(
            self.out.category,
            Some(Category::IdentityDocument | Category::HealthRecurring)
        );
        if self.out.provider.is_none()
            && !person_category
            && let Some(last) = last
        {
            for idx in first + 1..=last {
                let tok = &self.toks[idx];
                if tok.kind != TokKind::Word
                    || self.covered[idx]
                    || self.is_word(idx - 1, &["di", "del", "della", "of", "per", "for"])
                {
                    continue;
                }
                let raw = &self.input[tok.start..tok.end];
                let capitalized = raw.chars().next().is_some_and(char::is_uppercase);
                let is_keyword = month_from_word(&tok.norm).is_some()
                    || keyword_words().contains(tok.norm.as_str())
                    || LEADING_ARTICLES.contains(&tok.norm.as_str());
                if capitalized && !is_keyword && raw.chars().count() > 1 {
                    self.out.provider = Some(raw.to_owned());
                    self.mark(idx, idx, SpanKind::Provider, raw.to_owned(), false);
                    break;
                }
            }
        }
    }

    // -- finalize -------------------------------------------------------------

    fn finish(mut self) -> ParsedCapture {
        let today = self.today;
        // Trials: free now, paid afterwards, due when the trial ends.
        if self.out.is_trial {
            if self.out.post_promo_amount_cents.is_none()
                && let Some(amount) = self.out.amount_cents
                && amount > 0
            {
                // "prova Adobe 7 giorni 24€": the only price is the post-trial price
                self.out.post_promo_amount_cents = Some(amount);
                self.out.amount_cents = Some(0);
                self.out.is_promo_cliff = true;
            }
            if self.out.post_promo_amount_cents.is_some() && self.out.amount_cents.is_none() {
                self.out.amount_cents = Some(0);
            }
            if self.out.due_date.is_none()
                && let Some(days) = self.out.trial_days
            {
                let start = self.out.purchase_date.unwrap_or(today);
                let due = add_days(start, i64::from(days));
                self.out.due_date = Some(due);
                let label = self.tr(
                    &format!("Fine prova {}", format_short_it(due)),
                    &format!("Trial ends {}", due.format("%-d %b %Y")),
                );
                self.out.inferences.push(Inference {
                    field: "dueDate".into(),
                    label,
                });
            }
        }
        // Purchases: legal warranty and return math.
        let purchase_signal = self.out.warranty_months.is_some()
            || self.out.return_window_days.is_some()
            || self.out.category == Some(Category::WarrantyReturn);
        if purchase_signal && self.out.purchase_date.is_none() && self.out.due_date.is_none() {
            self.out.purchase_date = Some(today);
            let label = self.tr("Acquisto oggi", "Bought today");
            self.out.inferences.push(Inference {
                field: "purchaseDate".into(),
                label,
            });
        }
        if self.out.category == Some(Category::WarrantyReturn)
            && self.out.warranty_months.is_none()
            && self.out.purchase_date.is_some()
        {
            self.out.warranty_months = Some(24);
            let label = self.tr(
                "Garanzia legale 24 mesi (Codice del Consumo)",
                "24-month legal warranty (EU consumer law)",
            );
            self.out.inferences.push(Inference {
                field: "warrantyMonths".into(),
                label,
            });
        }
        if self.out.due_date.is_none()
            && let Some(purchase) = self.out.purchase_date
        {
            if let Some(months) = self.out.warranty_months {
                let due = add_months(purchase, i32::try_from(months).unwrap_or(24));
                self.out.due_date = Some(due);
                let label = self.tr(
                    &format!("Fine garanzia {}", format_short_it(due)),
                    &format!("Warranty ends {}", due.format("%-d %b %Y")),
                );
                self.out.inferences.push(Inference {
                    field: "dueDate".into(),
                    label,
                });
            } else if let Some(days) = self.out.return_window_days {
                let due = add_days(purchase, i64::from(days));
                self.out.due_date = Some(due);
            }
        }
        if self.out.is_promo_cliff && self.out.amount_cents.is_none() && !self.out.is_trial {
            self.out.is_promo_cliff = self.out.post_promo_amount_cents.is_some();
        }
        self.out.confidence = self.confidence();
        // Spans → UTF-16, sorted.
        let input = self.input;
        let mut spans: Vec<TokenSpan> = self
            .spans
            .into_iter()
            .map(|(s, e, kind, label)| TokenSpan {
                start: utf16_offset(input, s),
                end: utf16_offset(input, e),
                kind,
                label,
            })
            .collect();
        spans.sort_by_key(|s| (s.start, s.end));
        self.out.spans = spans;
        self.out
    }

    fn confidence(&self) -> f32 {
        let o = &self.out;
        let mut score: f32 = 0.0;
        if o.due_date.is_some() {
            score += 0.35;
        }
        if o.title.is_some() {
            score += 0.15;
        }
        if o.category.is_some() {
            score += 0.15;
        }
        if o.amount_cents.is_some() || o.post_promo_amount_cents.is_some() {
            score += 0.1;
        }
        if o.notice_period_days.is_some() {
            score += if o.inferences.iter().any(|i| i.field == "noticePeriodDays") {
                0.05
            } else {
                0.1
            };
        }
        if o.provider.is_some() {
            score += 0.05;
        }
        if o.warranty_months.is_some()
            || o.return_window_days.is_some()
            || o.trial_days.is_some()
            || o.recurrence_type.is_some()
        {
            score += 0.1;
        }
        score.min(1.0)
    }
}

fn is_ordinal_suffix(word: &str) -> bool {
    matches!(word, "st" | "nd" | "rd" | "th" | "o")
}

fn category_index(category: Category) -> usize {
    Category::ALL
        .iter()
        .position(|c| *c == category)
        .unwrap_or(Category::ALL.len() - 1)
}

fn recurrence_label_en(rt: RecurrenceType) -> &'static str {
    match rt {
        RecurrenceType::None => "One-off",
        RecurrenceType::Monthly => "Monthly",
        RecurrenceType::Quarterly => "Quarterly",
        RecurrenceType::Semiannual => "Semiannual",
        RecurrenceType::Annual => "Annual",
        RecurrenceType::Biennial => "Biennial",
        RecurrenceType::CustomDays => "Custom",
    }
}

fn recurrence_from_interval(value: i64, unit: Unit) -> (RecurrenceType, Option<u32>) {
    match (unit, value) {
        (Unit::Month, 1) | (Unit::Week, 4) => (RecurrenceType::Monthly, None),
        (Unit::Month, 3) => (RecurrenceType::Quarterly, None),
        (Unit::Month, 6) => (RecurrenceType::Semiannual, None),
        (Unit::Month, 12) | (Unit::Year, 1) => (RecurrenceType::Annual, None),
        (Unit::Month, 24) | (Unit::Year, 2) => (RecurrenceType::Biennial, None),
        _ => (
            RecurrenceType::CustomDays,
            u32::try_from(unit.days(value).clamp(1, 3650)).ok(),
        ),
    }
}

fn detect_language(toks: &[Tok]) -> Lang {
    const EN: &[&str] = &[
        "the",
        "expires",
        "expire",
        "expiring",
        "bought",
        "purchased",
        "warranty",
        "days",
        "months",
        "weeks",
        "years",
        "notice",
        "trial",
        "then",
        "renews",
        "renewal",
        "every",
        "today",
        "tomorrow",
        "free",
        "ends",
        "return",
        "due",
        "next",
        "insurance",
        "passport",
        "my",
        "of",
        "on",
        "in",
        "car",
        "rises",
        "after",
    ];
    const IT: &[&str] = &[
        "scade",
        "scadenza",
        "giorni",
        "gg",
        "mesi",
        "mese",
        "settimane",
        "anni",
        "preavviso",
        "garanzia",
        "reso",
        "prova",
        "gratuita",
        "poi",
        "oggi",
        "domani",
        "ogni",
        "il",
        "la",
        "di",
        "del",
        "tra",
        "fra",
        "comprato",
        "comprate",
        "acquistato",
        "sale",
        "passa",
        "entro",
        "prossimo",
        "assicurazione",
        "passaporto",
        "carta",
        "fibra",
        "luce",
        "al",
        "dopo",
    ];
    let mut en = 0;
    let mut it = 0;
    for tok in toks.iter().filter(|t| t.kind == TokKind::Word) {
        if EN.contains(&tok.norm.as_str()) {
            en += 1;
        }
        if IT.contains(&tok.norm.as_str()) {
            it += 1;
        }
    }
    if en > it { Lang::En } else { Lang::It }
}

/// Parses `24,90` / `1.299,00` / `1,299.00` / `11.99` / `480` into cents.
pub fn parse_amount(raw: &str) -> Option<i64> {
    if raw.contains('/') || raw.contains('-') || raw.is_empty() {
        return None;
    }
    let dots = raw.matches('.').count();
    let commas = raw.matches(',').count();
    let (int_part, frac_part): (String, String) = if dots > 0 && commas > 0 {
        let last_dot = raw.rfind('.')?;
        let last_comma = raw.rfind(',')?;
        let (dec_pos, thousand) = if last_dot > last_comma {
            (last_dot, ',')
        } else {
            (last_comma, '.')
        };
        let int: String = raw[..dec_pos].chars().filter(|c| *c != thousand).collect();
        if int.contains(['.', ',']) {
            return None;
        }
        let groups: Vec<&str> = raw[..dec_pos].split(thousand).collect();
        if groups.len() > 1 && groups[1..].iter().any(|g| g.len() != 3) {
            return None;
        }
        (int, raw[dec_pos + 1..].to_owned())
    } else if dots + commas == 0 {
        (raw.to_owned(), String::new())
    } else {
        let sep = if dots > 0 { '.' } else { ',' };
        let parts: Vec<&str> = raw.split(sep).collect();
        if parts.len() == 2 && (1..=2).contains(&parts[1].len()) {
            (parts[0].to_owned(), parts[1].to_owned())
        } else if parts.len() >= 2
            && !parts[0].is_empty()
            && parts[0].len() <= 3
            && parts[1..].iter().all(|p| p.len() == 3)
        {
            (parts.concat(), String::new())
        } else {
            return None;
        }
    };
    if int_part.is_empty() || int_part.len() > 10 || !int_part.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    if frac_part.len() > 2 || !frac_part.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let units: i64 = int_part.parse().ok()?;
    let cents: i64 = match frac_part.len() {
        0 => 0,
        1 => frac_part.parse::<i64>().ok()? * 10,
        _ => frac_part.parse::<i64>().ok()?,
    };
    let total = units.checked_mul(100)?.checked_add(cents)?;
    (total <= MAX_AMOUNT_CENTS).then_some(total)
}

fn expand_year(raw: &str) -> Option<i32> {
    let value: i32 = raw.parse().ok()?;
    match raw.len() {
        2 => Some(2000 + value),
        4 if (1900..=2200).contains(&value) => Some(value),
        _ => None,
    }
}

/// `12/03/2028` (d/m/y, falls back to m/d/y when unambiguous), `2027-08-18`,
/// `15.11.2027`, `15/11` (year inferred later).
fn parse_numeric_date(raw: &str) -> Option<DateValue> {
    let sep = ['/', '-', '.'].into_iter().find(|s| raw.contains(*s))?;
    let parts: Vec<&str> = raw.split(sep).collect();
    if sep == '.' && parts.len() != 3 {
        return None; // "11.99" is money, not a date
    }
    if parts
        .iter()
        .any(|p| p.is_empty() || !p.chars().all(|c| c.is_ascii_digit()))
    {
        return None;
    }
    match parts.as_slice() {
        [y, m, d] if y.len() == 4 => {
            let date = ymd(y.parse().ok()?, m.parse().ok()?, d.parse().ok()?)?;
            Some(DateValue::Exact(date))
        }
        [a, b, y] if a.len() <= 2 && b.len() <= 2 => {
            let year = expand_year(y)?;
            let (a, b): (u32, u32) = (a.parse().ok()?, b.parse().ok()?);
            ymd(year, b, a)
                .or_else(|| ymd(year, a, b))
                .map(DateValue::Exact)
        }
        [a, b] if sep == '/' && a.len() <= 2 && b.len() <= 2 => {
            let (a, b): (u32, u32) = (a.parse().ok()?, b.parse().ok()?);
            if (1..=12).contains(&b) && (1..=31).contains(&a) {
                Some(DateValue::DayMonth { day: a, month: b })
            } else if (1..=12).contains(&a) && (1..=31).contains(&b) {
                Some(DateValue::DayMonth { day: b, month: a })
            } else {
                None
            }
        }
        _ => None,
    }
}

/// First date on/after `today` with that month/day (handles 29 February).
pub fn next_occurrence(today: NaiveDate, month: u32, day: u32) -> Option<NaiveDate> {
    (0..=8).find_map(|offset| ymd(today.year() + offset, month, day).filter(|d| *d >= today))
}

/// Last date on/before `today` with that month/day.
pub fn previous_occurrence(today: NaiveDate, month: u32, day: u32) -> Option<NaiveDate> {
    (0..=8).find_map(|offset| ymd(today.year() - offset, month, day).filter(|d| *d <= today))
}

/// Next date (≥ today) falling on `day` of a month, clamped to short months.
pub fn next_day_of_month(today: NaiveDate, day: u32) -> Option<NaiveDate> {
    for offset in 0..=1 {
        let base = add_months(crate::domain::dates::first_of_month(today), offset);
        let last = end_of_month(base);
        let candidate = ymd(base.year(), base.month(), day.min(last.day()))?;
        if candidate >= today {
            return Some(candidate);
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn today() -> NaiveDate {
        NaiveDate::from_ymd_opt(2026, 12, 12).expect("date")
    }

    fn d(y: i32, m: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, day).expect("date")
    }

    fn kinds(p: &ParsedCapture) -> Vec<SpanKind> {
        p.spans.iter().map(|s| s.kind).collect()
    }

    #[test]
    fn fiber_promo_cliff_sentence() {
        let p = parse_smart_input(
            "Fibra Fastweb 24,90€ sale a 39,90€ 15 novembre preavviso 30gg",
            today(),
        );
        assert_eq!(p.title.as_deref(), Some("Fibra Fastweb"));
        assert_eq!(p.provider.as_deref(), Some("Fastweb"));
        assert_eq!(p.category, Some(Category::ContractPromo));
        assert_eq!(p.amount_cents, Some(2_490));
        assert_eq!(p.post_promo_amount_cents, Some(3_990));
        assert!(p.is_promo_cliff);
        assert_eq!(
            p.due_date,
            Some(d(2027, 11, 15)),
            "past day-month rolls to next year"
        );
        assert_eq!(p.notice_period_days, Some(30));
        assert_eq!(p.recurrence_type, Some(RecurrenceType::Monthly));
        let k = kinds(&p);
        for expected in [
            SpanKind::Amount,
            SpanKind::PromoAmount,
            SpanKind::DueDate,
            SpanKind::Notice,
            SpanKind::Provider,
        ] {
            assert!(k.contains(&expected), "missing {expected:?} in {k:?}");
        }
        assert!(p.confidence > 0.9);
    }

    #[test]
    fn passport_infers_six_month_rule_and_travel_pack() {
        let p = parse_smart_input("Passaporto scade 18 agosto 2027", today());
        assert_eq!(p.title.as_deref(), Some("Passaporto"));
        assert_eq!(p.category, Some(Category::IdentityDocument));
        assert_eq!(p.due_date, Some(d(2027, 8, 18)));
        assert_eq!(p.notice_period_days, Some(180));
        assert_eq!(p.pack_flags, vec![PackFlag::Travel]);
        assert!(
            p.inferences
                .iter()
                .any(|i| i.field == "noticePeriodDays" && i.label.contains("180"))
        );
    }

    #[test]
    fn headphones_purchase_with_warranty_and_return() {
        let p = parse_smart_input(
            "Cuffie Sony 299€ comprate oggi garanzia 24 mesi reso 14gg",
            today(),
        );
        assert_eq!(p.title.as_deref(), Some("Cuffie Sony"));
        assert_eq!(p.provider.as_deref(), Some("Sony"));
        assert_eq!(p.category, Some(Category::WarrantyReturn));
        assert_eq!(p.amount_cents, Some(29_900));
        assert_eq!(p.purchase_date, Some(today()));
        assert_eq!(p.warranty_months, Some(24));
        assert_eq!(p.return_window_days, Some(14));
        assert_eq!(p.due_date, Some(d(2028, 12, 12)));
        let draft = p.to_draft(1).expect("draft");
        assert!(draft.validate().is_ok());
    }

    #[test]
    fn free_trial_then_paid() {
        let p = parse_smart_input("Prova gratuita Adobe 7 giorni poi 24€", today());
        assert_eq!(p.title.as_deref(), Some("Prova gratuita Adobe"));
        assert_eq!(p.provider.as_deref(), Some("Adobe"));
        assert_eq!(p.category, Some(Category::SubscriptionTrial));
        assert!(p.is_trial);
        assert_eq!(p.trial_days, Some(7));
        assert_eq!(p.due_date, Some(d(2026, 12, 19)));
        assert_eq!(p.amount_cents, Some(0));
        assert_eq!(p.post_promo_amount_cents, Some(2_400));
        assert!(p.is_promo_cliff);
        assert_eq!(p.notice_period_days, Some(2));
        assert_eq!(p.recurrence_type, Some(RecurrenceType::Monthly));
    }

    #[test]
    fn english_sentences() {
        let p = parse_smart_input(
            "Car insurance renews on 12/03/2028 notice 30 days €480 yearly",
            today(),
        );
        assert_eq!(p.language, Lang::En);
        assert_eq!(p.title.as_deref(), Some("Car insurance"));
        assert_eq!(p.category, Some(Category::VehicleAsset));
        assert_eq!(p.due_date, Some(d(2028, 3, 12)));
        assert_eq!(p.notice_period_days, Some(30));
        assert_eq!(p.amount_cents, Some(48_000));
        assert_eq!(p.recurrence_type, Some(RecurrenceType::Annual));
        assert!(p.pack_flags.contains(&PackFlag::Emergency));

        let t = parse_smart_input("Netflix trial ends in 7 days then €15.99", today());
        assert_eq!(t.title.as_deref(), Some("Netflix trial"));
        assert_eq!(t.due_date, Some(d(2026, 12, 19)));
        assert_eq!(t.post_promo_amount_cents, Some(1_599));
        assert_eq!(t.amount_cents, Some(0));

        let w = parse_smart_input(
            "Sony headphones $299 bought today 2 year warranty 30-day return",
            today(),
        );
        assert_eq!(w.currency, "USD");
        assert_eq!(w.warranty_months, Some(24));
        assert_eq!(w.return_window_days, Some(30));
        assert_eq!(w.purchase_date, Some(today()));
    }

    #[test]
    fn relative_and_anchored_dates() {
        let p = parse_smart_input("Bollo auto tra 3 mesi", today());
        assert_eq!(p.title.as_deref(), Some("Bollo auto"));
        assert_eq!(p.due_date, Some(d(2027, 3, 12)));
        assert_eq!(p.category, Some(Category::VehicleAsset));

        let n = parse_smart_input("Netflix 13,99€ al mese ogni 5 del mese", today());
        assert_eq!(n.amount_cents, Some(1_399));
        assert_eq!(n.recurrence_type, Some(RecurrenceType::Monthly));
        assert_eq!(n.due_date, Some(d(2027, 1, 5)));

        let tomorrow = parse_smart_input("Dentista domani", today());
        assert_eq!(tomorrow.due_date, Some(d(2026, 12, 13)));
        assert_eq!(tomorrow.category, Some(Category::HealthRecurring));

        let eom = parse_smart_input("Revisione caldaia fine mese", today());
        assert_eq!(eom.due_date, Some(d(2026, 12, 31)));
        assert_eq!(eom.category, Some(Category::HomeMaintenance));
    }

    #[test]
    fn notice_value_first_and_month_year() {
        let p = parse_smart_input("Affitto disdetta 6 mesi prima scadenza 31/01/2028", today());
        assert_eq!(p.notice_period_days, Some(180));
        assert_eq!(p.due_date, Some(d(2028, 1, 31)));
        let m = parse_smart_input("Carta d'identità scade novembre 2027", today());
        assert_eq!(m.category, Some(Category::IdentityDocument));
        assert_eq!(m.due_date, Some(d(2027, 11, 30)));
        assert_eq!(m.notice_period_days, Some(90));
    }

    #[test]
    fn spans_use_utf16_offsets() {
        let input = "Fibra 24,90€ poi 39,90€";
        let p = parse_smart_input(input, today());
        let amount = p
            .spans
            .iter()
            .find(|s| s.kind == SpanKind::Amount)
            .expect("amount span");
        let utf16: Vec<u16> = input.encode_utf16().collect();
        let fragment = String::from_utf16(&utf16[amount.start..amount.end]).expect("utf16");
        assert_eq!(fragment, "24,90€");
        let promo = p
            .spans
            .iter()
            .find(|s| s.kind == SpanKind::PromoAmount)
            .expect("promo span");
        let fragment = String::from_utf16(&utf16[promo.start..promo.end]).expect("utf16");
        assert_eq!(fragment, "poi 39,90€");
    }

    #[test]
    fn amount_formats() {
        assert_eq!(parse_amount("24,90"), Some(2_490));
        assert_eq!(parse_amount("1.299,00"), Some(129_900));
        assert_eq!(parse_amount("1,299.00"), Some(129_900));
        assert_eq!(parse_amount("11.99"), Some(1_199));
        assert_eq!(parse_amount("1.299"), Some(129_900));
        assert_eq!(parse_amount("480"), Some(48_000));
        assert_eq!(parse_amount("12/03/2028"), None);
        assert_eq!(parse_amount("1.2.3"), None);
        assert_eq!(parse_amount("99999999999999"), None);
    }

    #[test]
    fn numeric_dates() {
        assert!(
            matches!(parse_numeric_date("12/03/2028"), Some(DateValue::Exact(x)) if x == d(2028, 3, 12))
        );
        assert!(
            matches!(parse_numeric_date("2027-08-18"), Some(DateValue::Exact(x)) if x == d(2027, 8, 18))
        );
        assert!(
            matches!(parse_numeric_date("15.11.2027"), Some(DateValue::Exact(x)) if x == d(2027, 11, 15))
        );
        assert!(
            matches!(parse_numeric_date("03/25/2027"), Some(DateValue::Exact(x)) if x == d(2027, 3, 25))
        );
        assert!(matches!(
            parse_numeric_date("29/02/2028"),
            Some(DateValue::Exact(_))
        ));
        assert!(parse_numeric_date("29/02/2027").is_none());
        assert!(parse_numeric_date("11.99").is_none());
    }

    #[test]
    fn leap_day_occurrences() {
        assert_eq!(
            next_occurrence(d(2026, 12, 12), 2, 29),
            Some(d(2028, 2, 29))
        );
        assert_eq!(
            previous_occurrence(d(2026, 12, 12), 2, 29),
            Some(d(2024, 2, 29))
        );
        assert_eq!(next_day_of_month(d(2027, 2, 10), 31), Some(d(2027, 2, 28)));
        assert_eq!(next_day_of_month(d(2027, 2, 28), 31), Some(d(2027, 2, 28)));
    }

    #[test]
    fn purchase_date_resolves_to_the_past() {
        let p = parse_smart_input(
            "Lavatrice Bosch comprata il 3 marzo garanzia 24 mesi",
            today(),
        );
        assert_eq!(p.purchase_date, Some(d(2026, 3, 3)));
        assert_eq!(p.due_date, Some(d(2028, 3, 3)));
        assert_eq!(p.provider.as_deref(), Some("Bosch"));
    }

    #[test]
    fn empty_and_noise_inputs_are_safe() {
        let p = parse_smart_input("", today());
        assert!(p.spans.is_empty());
        assert!(p.to_draft(1).is_none());
        let noise = parse_smart_input("€€€ /// --- 99999999999999999999 ✨ 🚀", today());
        assert!(noise.due_date.is_none());
        let long = "a".repeat(5_000);
        assert_eq!(
            parse_smart_input(&long, today()).input.chars().count(),
            MAX_INPUT_CHARS
        );
    }
}
