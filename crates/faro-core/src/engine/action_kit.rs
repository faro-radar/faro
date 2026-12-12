//! Action Kit: deterministic, ready-to-send formal Italian letters generated
//! from the item's real data (cancellation, 24-month legal warranty claim,
//! 14-day withdrawal, renewal quote request).
//!
//! The generator never invents personal data: missing fields are rendered as
//! explicit `[campo]` markers and listed in `missing_fields`, so the UI can ask
//! the user to complete them before sending.

use chrono::NaiveDate;
use serde::{Deserialize, Serialize};

use crate::domain::dates::{add_days, format_long_it};
use crate::domain::money::format_money_it;
use crate::domain::{Category, FaroError, FaroResult, HolderProfile, Item};
use crate::engine::action_window::{return_window, warranty_end};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ActionKitKind {
    /// Disdetta contratto / abbonamento.
    Cancellation,
    /// Richiesta di intervento in garanzia legale di conformità (24 mesi).
    LegalWarranty,
    /// Esercizio del diritto di recesso (reso 14 giorni).
    Withdrawal,
    /// Richiesta di preventivo per il rinnovo della polizza.
    RenewalQuote,
}

impl ActionKitKind {
    pub const ALL: [ActionKitKind; 4] = [
        ActionKitKind::Cancellation,
        ActionKitKind::LegalWarranty,
        ActionKitKind::Withdrawal,
        ActionKitKind::RenewalQuote,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            ActionKitKind::Cancellation => "cancellation",
            ActionKitKind::LegalWarranty => "legal_warranty",
            ActionKitKind::Withdrawal => "withdrawal",
            ActionKitKind::RenewalQuote => "renewal_quote",
        }
    }

    pub fn parse(value: &str) -> FaroResult<Self> {
        Self::ALL
            .into_iter()
            .find(|k| k.as_str() == value)
            .ok_or_else(|| FaroError::InvalidEnum {
                kind: "ActionKitKind",
                value: value.to_owned(),
            })
    }

    pub fn label_it(self) -> &'static str {
        match self {
            ActionKitKind::Cancellation => "Disdetta",
            ActionKitKind::LegalWarranty => "Garanzia legale 24 mesi",
            ActionKitKind::Withdrawal => "Recesso / Reso 14 giorni",
            ActionKitKind::RenewalQuote => "Preventivo di rinnovo",
        }
    }
}

/// A generated document, ready to copy or share via Mail / PEC / WhatsApp.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ActionKitDocument {
    pub kind: ActionKitKind,
    pub title: String,
    pub subject: String,
    pub body: String,
    pub legal_basis: Option<String>,
    pub recipient_hint: Option<String>,
    pub channels: Vec<String>,
    pub missing_fields: Vec<String>,
}

/// Kits that make sense for this item today, most relevant first.
pub fn available_kinds(item: &Item, today: NaiveDate) -> Vec<ActionKitKind> {
    let mut kinds = Vec::new();
    let returns_open = return_window(item, today).is_some_and(|r| r.is_open);
    match item.category {
        Category::WarrantyReturn => {
            if returns_open {
                kinds.push(ActionKitKind::Withdrawal);
            }
            if item.purchase_date.is_some() {
                kinds.push(ActionKitKind::LegalWarranty);
            }
        }
        Category::SubscriptionTrial | Category::ContractPromo => {
            kinds.push(ActionKitKind::Cancellation);
            if is_insurance(item) {
                kinds.push(ActionKitKind::RenewalQuote);
            }
        }
        Category::VehicleAsset | Category::HomeMaintenance => {
            if is_insurance(item) {
                kinds.push(ActionKitKind::RenewalQuote);
            }
            if item.recurrence_type.is_recurring() {
                kinds.push(ActionKitKind::Cancellation);
            }
        }
        Category::IdentityDocument | Category::HealthRecurring | Category::Custom => {
            if item.recurrence_type.is_recurring() && item.amount_cents.is_some() {
                kinds.push(ActionKitKind::Cancellation);
            }
        }
    }
    if returns_open && !kinds.contains(&ActionKitKind::Withdrawal) {
        kinds.insert(0, ActionKitKind::Withdrawal);
    }
    kinds
}

fn haystack(item: &Item) -> String {
    crate::engine::nlp_parser::normalize(&format!(
        "{} {} {}",
        item.title,
        item.provider.as_deref().unwrap_or_default(),
        item.tags.join(" ")
    ))
}

fn is_insurance(item: &Item) -> bool {
    let h = haystack(item);
    ["rca", "assicuraz", "polizza", "insurance", "kasko"]
        .iter()
        .any(|k| h.contains(k))
}

fn is_telecom(item: &Item) -> bool {
    let h = haystack(item);
    [
        "fibra", "adsl", "internet", "sim", "telefon", "mobile", "tv", "fttc", "ftth", "wifi",
    ]
    .iter()
    .any(|k| h.contains(k))
}

fn is_motor_insurance(item: &Item) -> bool {
    let h = haystack(item);
    item.category == Category::VehicleAsset
        && ["rca", "auto", "moto", "kasko"]
            .iter()
            .any(|k| h.contains(k))
}

struct Ctx<'a> {
    item: &'a Item,
    holder: &'a HolderProfile,
    missing: Vec<String>,
}

impl Ctx<'_> {
    fn field(&mut self, value: Option<&str>, name: &str) -> String {
        match value.map(str::trim).filter(|v| !v.is_empty()) {
            Some(v) => v.to_owned(),
            None => {
                if !self.missing.iter().any(|m| m == name) {
                    self.missing.push(name.to_owned());
                }
                format!("[{name}]")
            }
        }
    }

    fn name(&mut self) -> String {
        let value = self.holder.full_name.clone();
        self.field(value.as_deref(), "Nome e Cognome")
    }

    fn provider(&mut self) -> String {
        let value = self.item.provider.clone();
        self.field(value.as_deref(), "Fornitore")
    }

    fn address_block(&mut self) -> String {
        let address = self.holder.address.clone();
        let city = self.holder.city.clone();
        let address = self.field(address.as_deref(), "Indirizzo");
        let city = self.field(city.as_deref(), "Città");
        format!("{address}\n{city}")
    }

    fn signature(&mut self, today: NaiveDate) -> String {
        let city = self.holder.city.clone();
        let place = self.field(city.as_deref(), "Città");
        let name = self.name();
        let mut contacts = Vec::new();
        if let Some(email) = self
            .holder
            .email
            .as_deref()
            .filter(|e| !e.trim().is_empty())
        {
            contacts.push(format!("E-mail: {email}"));
        }
        if let Some(phone) = self
            .holder
            .phone
            .as_deref()
            .filter(|p| !p.trim().is_empty())
        {
            contacts.push(format!("Tel.: {phone}"));
        }
        let contacts = if contacts.is_empty() {
            String::new()
        } else {
            format!("\n{}", contacts.join(" · "))
        };
        format!("{place}, {}\n\n{name}{contacts}", format_long_it(today))
    }
}

/// Generates a formal letter for `item`.
pub fn generate(
    kind: ActionKitKind,
    item: &Item,
    holder: &HolderProfile,
    today: NaiveDate,
) -> ActionKitDocument {
    let mut ctx = Ctx {
        item,
        holder,
        missing: Vec::new(),
    };
    let (title, subject, body, legal_basis) = match kind {
        ActionKitKind::Cancellation => cancellation(&mut ctx, today),
        ActionKitKind::LegalWarranty => legal_warranty(&mut ctx, today),
        ActionKitKind::Withdrawal => withdrawal(&mut ctx, today),
        ActionKitKind::RenewalQuote => renewal_quote(&mut ctx, today),
    };
    let recipient_hint = item
        .provider_email
        .clone()
        .or_else(|| item.action_url.clone());
    let mut channels = vec!["E-mail".to_owned(), "PEC".to_owned()];
    if matches!(
        kind,
        ActionKitKind::Cancellation | ActionKitKind::Withdrawal
    ) {
        channels.push("Raccomandata A/R".to_owned());
    }
    channels.push("WhatsApp".to_owned());
    ActionKitDocument {
        kind,
        title,
        subject,
        body,
        legal_basis,
        recipient_hint,
        channels,
        missing_fields: ctx.missing,
    }
}

fn reference_line(item: &Item) -> String {
    let mut refs = Vec::new();
    if let Some(code) = item.customer_code.as_deref() {
        refs.push(format!("codice cliente {code}"));
    }
    if let Some(policy) = item.policy_or_doc_number.as_deref() {
        refs.push(format!("n. {policy}"));
    }
    if let Some(serial) = item.serial_number.as_deref() {
        refs.push(format!("numero di serie {serial}"));
    }
    if refs.is_empty() {
        String::new()
    } else {
        format!(" ({})", refs.join(", "))
    }
}

fn cancellation(ctx: &mut Ctx<'_>, today: NaiveDate) -> (String, String, String, Option<String>) {
    let item = ctx.item;
    let provider = ctx.provider();
    let name = ctx.name();
    let address = ctx.address_block();
    let refs = reference_line(item);
    let effective = if item.due_date >= today {
        format!(
            "con effetto dalla prima data utile e comunque entro il {} (termine del periodo in corso)",
            format_long_it(item.due_date)
        )
    } else {
        "con effetto dalla prima data utile".to_owned()
    };
    let notice = if item.notice_period_days > 0 {
        format!(
            ", nel rispetto del preavviso contrattuale di {} giorni",
            item.notice_period_days
        )
    } else {
        String::new()
    };
    let legal_basis = is_telecom(item).then(|| {
        "Art. 1, comma 3, D.L. 31 gennaio 2007, n. 7 (conv. L. 40/2007): recesso dai contratti di comunicazione elettronica senza penali, salvi i costi giustificati.".to_owned()
    });
    let legal_clause = if legal_basis.is_some() {
        "\n\nLa presente è inviata anche ai sensi dell'art. 1, comma 3, del D.L. n. 7/2007, con richiesta di non applicare penali né costi non giustificati."
    } else {
        ""
    };
    let promo = match (
        item.is_promo_cliff,
        item.amount_cents,
        item.post_promo_amount_cents,
    ) {
        (true, Some(now), Some(post)) if post > now => format!(
            "\n\nSegnalo inoltre che alla scadenza della promozione il canone passerebbe da {} a {}: la presente vale anche come rifiuto di tale variazione.",
            format_money_it(now, &item.currency),
            format_money_it(post, &item.currency)
        ),
        _ => String::new(),
    };
    let signature = ctx.signature(today);
    let subject = format!("Disdetta {}{}", item.title, refs);
    let body = format!(
        "{name}\n{address}\n\nSpett.le {provider}\n\nOggetto: {subject}\n\nIl/La sottoscritto/a {name}, titolare del contratto «{title}»{refs}, comunica con la presente la propria volontà di recedere dal contratto {effective}{notice}.\n\nChiede pertanto:\n• la cessazione del servizio e di ogni addebito successivo alla data di efficacia della disdetta;\n• la conferma scritta dell'avvenuta ricezione della presente;\n• l'indicazione delle eventuali modalità di restituzione di apparati o dispositivi.{promo}{legal_clause}\n\nDistinti saluti.\n\n{signature}",
        title = item.title,
    );
    (
        format!("Disdetta · {}", item.title),
        subject,
        body,
        legal_basis,
    )
}

fn legal_warranty(ctx: &mut Ctx<'_>, today: NaiveDate) -> (String, String, String, Option<String>) {
    let item = ctx.item;
    let provider = ctx.provider();
    let name = ctx.name();
    let address = ctx.address_block();
    let purchase = match item.purchase_date {
        Some(d) => format_long_it(d),
        None => ctx.field(None, "Data di acquisto"),
    };
    let price = item
        .amount_cents
        .map(|c| format!(", al prezzo di {}", format_money_it(c, &item.currency)))
        .unwrap_or_default();
    let serial = item
        .serial_number
        .as_deref()
        .map(|s| format!(", numero di serie {s}"))
        .unwrap_or_default();
    let defect = ctx.field(None, "Descrizione del difetto");
    let within = match warranty_end(item) {
        Some(end) if end >= today => format!(
            "Il difetto si è manifestato entro il periodo di garanzia legale, che termina il {}.",
            format_long_it(end)
        ),
        Some(end) => format!(
            "Si precisa che il periodo di garanzia legale risulta terminato il {}: si richiede comunque una verifica del caso.",
            format_long_it(end)
        ),
        None => "Il difetto si è manifestato entro 24 mesi dalla consegna del bene.".to_owned(),
    };
    let signature = ctx.signature(today);
    let subject = format!(
        "Richiesta di intervento in garanzia legale di conformità – {}",
        item.title
    );
    let body = format!(
        "{name}\n{address}\n\nSpett.le {provider}\n\nOggetto: {subject}\n\nIl/La sottoscritto/a {name} ha acquistato in data {purchase} il prodotto «{title}»{serial}{price}, come risulta dalla prova d'acquisto allegata.\n\nIl prodotto presenta il seguente difetto di conformità: {defect}.\n\n{within}\n\nAi sensi degli artt. 128 e seguenti del D.Lgs. 6 settembre 2005, n. 206 (Codice del Consumo), e in particolare dell'art. 135-bis, chiede il ripristino della conformità del bene mediante riparazione o sostituzione, senza spese e entro un periodo di tempo ragionevole, riservandosi in mancanza di richiedere la riduzione del prezzo o la risoluzione del contratto.\n\nResta in attesa di indicazioni sulle modalità di consegna o ritiro del prodotto.\n\nDistinti saluti.\n\n{signature}\n\nAllegati: prova d'acquisto.",
        title = item.title,
    );
    (
        format!("Garanzia legale · {}", item.title),
        subject,
        body,
        Some("D.Lgs. 206/2005 (Codice del Consumo), artt. 128 ss. e art. 135-bis: garanzia legale di conformità di 24 mesi.".to_owned()),
    )
}

fn withdrawal(ctx: &mut Ctx<'_>, today: NaiveDate) -> (String, String, String, Option<String>) {
    let item = ctx.item;
    let provider = ctx.provider();
    let name = ctx.name();
    let address = ctx.address_block();
    let (purchase, deadline) = match (item.purchase_date, item.return_window_days) {
        (Some(p), Some(days)) => (format_long_it(p), Some(add_days(p, i64::from(days)))),
        (Some(p), None) => (format_long_it(p), Some(add_days(p, 14))),
        (None, _) => (ctx.field(None, "Data di consegna"), None),
    };
    let order = item
        .customer_code
        .as_deref()
        .or(item.policy_or_doc_number.as_deref())
        .map(str::to_owned);
    let order = match order {
        Some(o) => o,
        None => ctx.field(None, "Numero d'ordine"),
    };
    let price = item
        .amount_cents
        .map(|c| format_money_it(c, &item.currency))
        .unwrap_or_else(|| "[Importo pagato]".to_owned());
    let deadline_line = deadline
        .map(|d| {
            format!(
                " Il termine per l'esercizio del recesso scade il {}.",
                format_long_it(d)
            )
        })
        .unwrap_or_default();
    let signature = ctx.signature(today);
    let subject = format!("Esercizio del diritto di recesso – ordine {order}");
    let body = format!(
        "{name}\n{address}\n\nSpett.le {provider}\n\nOggetto: {subject}\n\nIl/La sottoscritto/a {name} comunica, ai sensi degli artt. 52 e seguenti del D.Lgs. 6 settembre 2005, n. 206 (Codice del Consumo), di esercitare il diritto di recesso dal contratto di acquisto del prodotto «{title}» (ordine {order}), ricevuto in data {purchase}.{deadline_line}\n\nChiede il rimborso dell'importo pagato ({price}), comprensivo delle spese di consegna standard, entro 14 giorni dal ricevimento della presente, come previsto dall'art. 56 del Codice del Consumo, utilizzando lo stesso mezzo di pagamento impiegato per l'acquisto.\n\nIl prodotto sarà restituito integro secondo le modalità che vorrete indicare.\n\nDistinti saluti.\n\n{signature}",
        title = item.title,
    );
    (
        format!("Recesso 14 giorni · {}", item.title),
        subject,
        body,
        Some("D.Lgs. 206/2005, artt. 52-59: diritto di recesso entro 14 giorni per i contratti a distanza e fuori dai locali commerciali; rimborso entro 14 giorni (art. 56).".to_owned()),
    )
}

fn renewal_quote(ctx: &mut Ctx<'_>, today: NaiveDate) -> (String, String, String, Option<String>) {
    let item = ctx.item;
    let provider = ctx.provider();
    let name = ctx.name();
    let address = ctx.address_block();
    let policy = match item.policy_or_doc_number.clone() {
        Some(p) => p,
        None => ctx.field(None, "Numero di polizza"),
    };
    let premium = item
        .amount_cents
        .map(|c| {
            format!(
                " L'attuale premio annuo è pari a {}.",
                format_money_it(c, &item.currency)
            )
        })
        .unwrap_or_default();
    let motor = is_motor_insurance(item);
    let motor_line = if motor {
        "\n\nRicordo che il contratto RCA auto non è soggetto a tacito rinnovo (art. 170-bis del D.Lgs. 209/2005, Codice delle Assicurazioni Private) e che la copertura resta operante per i 15 giorni successivi alla scadenza."
    } else {
        ""
    };
    let signature = ctx.signature(today);
    let subject = format!("Richiesta di preventivo per il rinnovo – polizza n. {policy}");
    let body = format!(
        "{name}\n{address}\n\nSpett.le {provider}\n\nOggetto: {subject}\n\nIn vista della scadenza della polizza «{title}» n. {policy}, prevista per il {due}, chiedo di ricevere un preventivo di rinnovo con il dettaglio di premio, garanzie, massimali e franchigie.{premium}\n\nVi informo che sto confrontando proposte alternative: una condizione economica migliorativa sarà determinante per la scelta del rinnovo.{motor_line}\n\nResto in attesa di un vostro riscontro entro il {reply_by}.\n\nDistinti saluti.\n\n{signature}",
        title = item.title,
        due = format_long_it(item.due_date),
        reply_by = format_long_it(add_days(today, 7).min(item.due_date.max(today))),
    );
    (
        format!("Preventivo rinnovo · {}", item.title),
        subject,
        body,
        motor.then(|| "D.Lgs. 209/2005 (Codice delle Assicurazioni Private), art. 170-bis: nessun tacito rinnovo della RCA auto, copertura prorogata di 15 giorni.".to_owned()),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::{ItemDraft, RecurrenceType};

    fn d(y: i32, m: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, day).expect("date")
    }

    fn holder() -> HolderProfile {
        HolderProfile {
            full_name: Some("Giulia Rossi".into()),
            address: Some("Via Roma 1".into()),
            city: Some("Milano".into()),
            email: Some("giulia@example.com".into()),
            phone: None,
        }
    }

    fn fibra() -> Item {
        let mut draft = ItemDraft::new(1, "Fibra Fastweb", Category::ContractPromo, d(2027, 1, 2));
        draft.provider = Some("Fastweb".into());
        draft.customer_code = Some("FW-7781203".into());
        draft.amount_cents = Some(2_490);
        draft.post_promo_amount_cents = Some(3_990);
        draft.is_promo_cliff = true;
        draft.recurrence_type = RecurrenceType::Monthly;
        draft.notice_period_days = 30;
        Item::from_draft(3, draft, "2026-01-01T00:00:00Z")
    }

    #[test]
    fn cancellation_is_complete_and_deterministic() {
        let today = d(2026, 12, 12);
        let doc = generate(ActionKitKind::Cancellation, &fibra(), &holder(), today);
        assert!(doc.missing_fields.is_empty(), "{:?}", doc.missing_fields);
        assert!(doc.body.contains("Spett.le Fastweb"));
        assert!(doc.body.contains("codice cliente FW-7781203"));
        assert!(doc.body.contains("2 gennaio 2027"));
        assert!(doc.body.contains("preavviso contrattuale di 30 giorni"));
        assert!(doc.body.contains("da € 24,90 a € 39,90"));
        assert!(doc.body.contains("D.L. n. 7/2007"));
        assert!(doc.body.contains("Milano, 12 dicembre 2026"));
        assert!(doc.legal_basis.is_some());
        assert_eq!(
            doc,
            generate(ActionKitKind::Cancellation, &fibra(), &holder(), today)
        );
    }

    #[test]
    fn missing_personal_data_is_marked_not_invented() {
        let doc = generate(
            ActionKitKind::Cancellation,
            &fibra(),
            &HolderProfile::default(),
            d(2026, 12, 12),
        );
        assert!(doc.body.contains("[Nome e Cognome]"));
        assert!(doc.missing_fields.contains(&"Nome e Cognome".to_owned()));
        assert!(doc.missing_fields.contains(&"Città".to_owned()));
    }

    #[test]
    fn warranty_and_withdrawal_letters() {
        let mut draft = ItemDraft::new(
            1,
            "Cuffie Sony WH-1000XM6",
            Category::WarrantyReturn,
            d(2028, 12, 7),
        );
        draft.provider = Some("MediaWorld".into());
        draft.purchase_date = Some(d(2026, 12, 7));
        draft.warranty_months = Some(24);
        draft.return_window_days = Some(14);
        draft.amount_cents = Some(39_900);
        draft.serial_number = Some("SN-5501-XM6".into());
        let item = Item::from_draft(8, draft, "2026-12-07T10:00:00Z");
        let today = d(2026, 12, 12);
        assert_eq!(
            available_kinds(&item, today),
            vec![ActionKitKind::Withdrawal, ActionKitKind::LegalWarranty]
        );
        let warranty = generate(ActionKitKind::LegalWarranty, &item, &holder(), today);
        assert!(warranty.body.contains("artt. 128 e seguenti"));
        assert!(warranty.body.contains("135-bis"));
        assert!(warranty.body.contains("SN-5501-XM6"));
        assert!(warranty.body.contains("7 dicembre 2028"));
        assert!(
            warranty
                .missing_fields
                .contains(&"Descrizione del difetto".to_owned())
        );
        let withdrawal = generate(ActionKitKind::Withdrawal, &item, &holder(), today);
        assert!(withdrawal.body.contains("artt. 52 e seguenti"));
        assert!(withdrawal.body.contains("21 dicembre 2026"));
        assert!(withdrawal.body.contains("€ 399,00"));
        assert_eq!(
            available_kinds(&item, d(2027, 2, 1)),
            vec![ActionKitKind::LegalWarranty]
        );
    }

    #[test]
    fn motor_insurance_quote_mentions_no_tacit_renewal() {
        let mut draft = ItemDraft::new(1, "RCA Auto", Category::VehicleAsset, d(2027, 1, 7));
        draft.provider = Some("UnipolSai".into());
        draft.policy_or_doc_number = Some("RCA-2026-55821".into());
        draft.amount_cents = Some(54_800);
        draft.recurrence_type = RecurrenceType::Annual;
        let item = Item::from_draft(5, draft, "2026-01-01T00:00:00Z");
        let kinds = available_kinds(&item, d(2026, 12, 12));
        assert_eq!(kinds[0], ActionKitKind::RenewalQuote);
        let doc = generate(
            ActionKitKind::RenewalQuote,
            &item,
            &holder(),
            d(2026, 12, 12),
        );
        assert!(doc.body.contains("170-bis"));
        assert!(doc.body.contains("€ 548,00"));
        assert!(doc.body.contains("RCA-2026-55821"));
        assert!(doc.body.contains("19 dicembre 2026"));
    }

    #[test]
    fn kind_codes_roundtrip() {
        for kind in ActionKitKind::ALL {
            assert_eq!(ActionKitKind::parse(kind.as_str()).expect("parse"), kind);
        }
        assert!(ActionKitKind::parse("nope").is_err());
    }
}
