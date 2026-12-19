//! 28 Blueprint templates with real-world rules already configured.

use chrono::NaiveDate;
use serde::Serialize;

use crate::domain::dates::{add_days, add_months};
use crate::domain::{Category, ItemDraft, PackFlag, RecurrenceType};
use crate::engine::nlp_parser::normalize;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum BlueprintGroup {
    Identity,
    Purchases,
    Contracts,
    Subscriptions,
    Vehicle,
    Home,
    Health,
}

impl BlueprintGroup {
    pub fn label_it(self) -> &'static str {
        match self {
            BlueprintGroup::Identity => "Documenti",
            BlueprintGroup::Purchases => "Acquisti",
            BlueprintGroup::Contracts => "Contratti",
            BlueprintGroup::Subscriptions => "Abbonamenti",
            BlueprintGroup::Vehicle => "Auto & Moto",
            BlueprintGroup::Home => "Casa",
            BlueprintGroup::Health => "Salute",
        }
    }
}

/// How the default due date is derived when a blueprint is applied.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case", tag = "type", content = "value")]
pub enum DueRule {
    /// User must pick the real date; `months` is only the initial picker value.
    PickDate { months: u32 },
    /// Purchase today + warranty months.
    WarrantyFromPurchase,
    /// Purchase today + return window.
    ReturnFromPurchase,
    /// Today + N days (e.g. trial length).
    DaysFromToday(u32),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Blueprint {
    pub id: &'static str,
    pub name: &'static str,
    pub group: BlueprintGroup,
    pub category: Category,
    pub icon: &'static str,
    pub rule: &'static str,
    pub notice_period_days: u32,
    pub warranty_months: Option<u32>,
    pub return_window_days: Option<u32>,
    pub recurrence_type: RecurrenceType,
    pub is_promo_cliff: bool,
    pub pack_flags: &'static [PackFlag],
    pub due_rule: DueRule,
    pub keywords: &'static [&'static str],
}

impl Blueprint {
    /// True when the user has to type the real deadline.
    pub fn requires_due_date(&self) -> bool {
        matches!(self.due_rule, DueRule::PickDate { .. })
    }
}

#[allow(clippy::too_many_arguments)] // private builder for the static catalogue
const fn bp(
    id: &'static str,
    name: &'static str,
    group: BlueprintGroup,
    category: Category,
    icon: &'static str,
    rule: &'static str,
    notice_period_days: u32,
    recurrence_type: RecurrenceType,
    due_rule: DueRule,
) -> Blueprint {
    Blueprint {
        id,
        name,
        group,
        category,
        icon,
        rule,
        notice_period_days,
        warranty_months: None,
        return_window_days: None,
        recurrence_type,
        is_promo_cliff: false,
        pack_flags: &[],
        due_rule,
        keywords: &[],
    }
}

const TRAVEL: &[PackFlag] = &[PackFlag::Travel];
const EMERGENCY: &[PackFlag] = &[PackFlag::Emergency];

use BlueprintGroup as G;
use Category as C;
use RecurrenceType as R;

/// The full catalogue, in display order.
pub static BLUEPRINTS: [Blueprint; 28] = [
    Blueprint {
        pack_flags: TRAVEL,
        keywords: &["passport", "estero", "viaggio"],
        ..bp(
            "passport",
            "Passaporto",
            G::Identity,
            C::IdentityDocument,
            "plane",
            "Avviso 6 mesi prima: molti Paesi extra-UE richiedono 6 mesi di validità residua all'ingresso.",
            180,
            R::None,
            DueRule::PickDate { months: 24 },
        )
    },
    Blueprint {
        pack_flags: TRAVEL,
        keywords: &["cie", "documento", "identity card"],
        ..bp(
            "identity_card",
            "Carta d'Identità (CIE)",
            G::Identity,
            C::IdentityDocument,
            "id-card",
            "La CIE si rinnova su appuntamento in Comune: 90 giorni di margine evitano code e attese.",
            90,
            R::None,
            DueRule::PickDate { months: 24 },
        )
    },
    Blueprint {
        keywords: &["licence", "guida"],
        ..bp(
            "driving_licence",
            "Patente di Guida",
            G::Identity,
            C::IdentityDocument,
            "car-front",
            "Per il rinnovo serve la visita medica: muoviti 3 mesi prima della scadenza.",
            90,
            R::None,
            DueRule::PickDate { months: 24 },
        )
    },
    Blueprint {
        pack_flags: EMERGENCY,
        keywords: &["sanitaria", "health card", "ts"],
        ..bp(
            "health_card",
            "Tessera Sanitaria",
            G::Identity,
            C::IdentityDocument,
            "heart-pulse",
            "Indispensabile per farmaci e pronto soccorso: verifica di aver ricevuto la nuova tessera.",
            30,
            R::None,
            DueRule::PickDate { months: 24 },
        )
    },
    Blueprint {
        pack_flags: TRAVEL,
        keywords: &["esta", "visa", "viaggio"],
        ..bp(
            "visa",
            "Visto / ESTA",
            G::Identity,
            C::IdentityDocument,
            "stamp",
            "Richiedi o rinnova il visto con almeno 60 giorni di anticipo sulla partenza.",
            60,
            R::None,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        warranty_months: Some(24),
        return_window_days: Some(14),
        keywords: &["smartphone", "laptop", "cuffie", "tv", "elettronica"],
        ..bp(
            "electronics",
            "Elettronica (24m + 14g)",
            G::Purchases,
            C::WarrantyReturn,
            "smartphone",
            "Garanzia legale di conformità 24 mesi + recesso 14 giorni per gli acquisti online.",
            30,
            R::None,
            DueRule::WarrantyFromPurchase,
        )
    },
    Blueprint {
        warranty_months: Some(24),
        return_window_days: Some(14),
        keywords: &["lavatrice", "frigo", "forno", "lavastoviglie"],
        ..bp(
            "appliance",
            "Elettrodomestico",
            G::Purchases,
            C::WarrantyReturn,
            "washing-machine",
            "Conserva la prova d'acquisto: 24 mesi di garanzia legale, spesso estendibili registrando il prodotto.",
            30,
            R::None,
            DueRule::WarrantyFromPurchase,
        )
    },
    Blueprint {
        return_window_days: Some(30),
        keywords: &["reso", "return", "ecommerce", "taglia"],
        ..bp(
            "quick_return",
            "Reso Rapido (30 gg)",
            G::Purchases,
            C::WarrantyReturn,
            "package-open",
            "Molti store concedono 30 giorni per il reso: la finestra d'azione si apre subito.",
            7,
            R::None,
            DueRule::ReturnFromPurchase,
        )
    },
    Blueprint {
        is_promo_cliff: true,
        keywords: &["internet", "adsl", "ftth", "wifi"],
        ..bp(
            "fiber_promo",
            "Fibra con aumento di prezzo",
            G::Contracts,
            C::ContractPromo,
            "wifi",
            "Disdici o rinegozia 30 giorni prima che il canone promozionale salti al prezzo pieno.",
            30,
            R::Monthly,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        is_promo_cliff: true,
        keywords: &["energia", "bolletta", "luce", "gas"],
        ..bp(
            "power_gas",
            "Luce & Gas",
            G::Contracts,
            C::ContractPromo,
            "zap",
            "Fine del prezzo bloccato: confronta le offerte 30 giorni prima per non subire il rincaro.",
            30,
            R::Monthly,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        keywords: &["locazione", "casa", "rent"],
        ..bp(
            "rent",
            "Affitto",
            G::Contracts,
            C::ContractPromo,
            "key-round",
            "Disdetta tipica con 6 mesi di preavviso: segnala la data con largo anticipo.",
            180,
            R::Monthly,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        is_promo_cliff: true,
        keywords: &["telefono", "mobile", "operatore"],
        ..bp(
            "mobile_sim",
            "SIM & Telefonia",
            G::Contracts,
            C::ContractPromo,
            "smartphone-nfc",
            "Rimodulazioni frequenti: hai 30 giorni per cambiare operatore senza penali.",
            30,
            R::Monthly,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        pack_flags: EMERGENCY,
        keywords: &["bancomat", "prepagata", "credit card"],
        ..bp(
            "credit_card",
            "Carta di Credito",
            G::Contracts,
            C::ContractPromo,
            "credit-card",
            "Controlla canone annuo e arrivo della nuova carta prima della scadenza.",
            30,
            R::Annual,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        is_promo_cliff: true,
        keywords: &["trial", "gratis", "free"],
        ..bp(
            "free_trial",
            "Prova Gratuita",
            G::Subscriptions,
            C::SubscriptionTrial,
            "timer",
            "Disdici 48 ore prima della fine della prova: dopo scatta l'addebito automatico.",
            2,
            R::Monthly,
            DueRule::DaysFromToday(7),
        )
    },
    Blueprint {
        keywords: &["netflix", "spotify", "disney", "dazn", "prime"],
        ..bp(
            "streaming",
            "Streaming",
            G::Subscriptions,
            C::SubscriptionTrial,
            "tv",
            "Rinnovo automatico mensile: ogni mese chiediti se lo usi davvero.",
            3,
            R::Monthly,
            DueRule::PickDate { months: 1 },
        )
    },
    Blueprint {
        keywords: &["software", "licenza", "cloud", "adobe"],
        ..bp(
            "saas",
            "Software & SaaS",
            G::Subscriptions,
            C::SubscriptionTrial,
            "app-window",
            "Licenze annuali: disattiva il rinnovo automatico se non ti serve più.",
            7,
            R::Annual,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        keywords: &["gym", "fitness", "piscina"],
        ..bp(
            "gym",
            "Palestra",
            G::Subscriptions,
            C::SubscriptionTrial,
            "dumbbell",
            "Molti contratti chiedono 30 giorni di disdetta scritta prima del rinnovo.",
            30,
            R::Annual,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        keywords: &["dominio", "hosting", "sito", "ssl"],
        ..bp(
            "domain",
            "Dominio & Hosting",
            G::Subscriptions,
            C::SubscriptionTrial,
            "globe",
            "Un dominio scaduto può finire all'asta: rinnova con un mese di margine.",
            30,
            R::Annual,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        pack_flags: EMERGENCY,
        keywords: &["assicurazione", "polizza", "auto"],
        ..bp(
            "car_insurance",
            "RCA Auto",
            G::Vehicle,
            C::VehicleAsset,
            "shield",
            "Nessun tacito rinnovo (art. 170-bis CAP): confronta preventivi 30 giorni prima, copertura estesa 15 giorni.",
            30,
            R::Annual,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        keywords: &["mot", "collaudo"],
        ..bp(
            "inspection",
            "Revisione",
            G::Vehicle,
            C::VehicleAsset,
            "clipboard-check",
            "Prima revisione a 4 anni dall'immatricolazione, poi ogni 2 anni.",
            30,
            R::Biennial,
            DueRule::PickDate { months: 24 },
        )
    },
    Blueprint {
        keywords: &["tassa", "auto", "road tax"],
        ..bp(
            "road_tax",
            "Bollo Auto",
            G::Vehicle,
            C::VehicleAsset,
            "receipt",
            "Si paga entro l'ultimo giorno del mese successivo a quello di scadenza.",
            30,
            R::Annual,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        keywords: &["gomme", "pneumatici", "officina", "service"],
        ..bp(
            "service_tyres",
            "Tagliando & Gomme",
            G::Vehicle,
            C::VehicleAsset,
            "wrench",
            "Gomme invernali obbligatorie dal 15 novembre al 15 aprile su molte strade: prenota per tempo.",
            30,
            R::Semiannual,
            DueRule::PickDate { months: 6 },
        )
    },
    Blueprint {
        keywords: &["fumi", "impianto", "bollino"],
        ..bp(
            "boiler",
            "Caldaia",
            G::Home,
            C::HomeMaintenance,
            "flame",
            "Controllo di efficienza energetica periodico, da annotare sul libretto di impianto.",
            30,
            R::Annual,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        keywords: &["condizionatore", "climatizzatore", "filtri"],
        ..bp(
            "ac_filters",
            "Filtri Condizionatore",
            G::Home,
            C::HomeMaintenance,
            "air-vent",
            "Pulisci i filtri prima dell'estate: aria più sana e consumi più bassi.",
            14,
            R::Annual,
            DueRule::PickDate { months: 6 },
        )
    },
    Blueprint {
        pack_flags: EMERGENCY,
        keywords: &["polizza", "abitazione", "furto", "incendio"],
        ..bp(
            "home_insurance",
            "Assicurazione Casa",
            G::Home,
            C::HomeMaintenance,
            "house-plus",
            "Confronta il premio 60 giorni prima del rinnovo: le polizze casa spesso si rinnovano tacitamente.",
            60,
            R::Annual,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        keywords: &["denti", "igiene", "dental"],
        ..bp(
            "dentist",
            "Dentista & Igiene",
            G::Health,
            C::HealthRecurring,
            "smile",
            "Controllo e igiene professionale ogni 6 mesi.",
            14,
            R::Semiannual,
            DueRule::PickDate { months: 6 },
        )
    },
    Blueprint {
        keywords: &["visita", "esami", "analisi", "medico"],
        ..bp(
            "checkup",
            "Visite di Controllo",
            G::Health,
            C::HealthRecurring,
            "stethoscope",
            "Prenota con 2 settimane di anticipo per superare le liste d'attesa.",
            14,
            R::Annual,
            DueRule::PickDate { months: 12 },
        )
    },
    Blueprint {
        pack_flags: EMERGENCY,
        keywords: &["farmaci", "ricetta", "terapia", "medicine"],
        ..bp(
            "medicines",
            "Farmaci & Ricette",
            G::Health,
            C::HealthRecurring,
            "pill",
            "Rinnova la ricetta 7 giorni prima di finire le scorte.",
            7,
            R::Monthly,
            DueRule::PickDate { months: 1 },
        )
    },
];

/// All blueprints.
pub fn all() -> &'static [Blueprint] {
    &BLUEPRINTS
}

/// Looks a blueprint up by id.
pub fn by_id(id: &str) -> Option<&'static Blueprint> {
    BLUEPRINTS.iter().find(|b| b.id == id)
}

/// Accent-insensitive filter on name, rule and keywords.
pub fn search(query: &str) -> Vec<&'static Blueprint> {
    let terms: Vec<String> = normalize(query)
        .split_whitespace()
        .map(str::to_owned)
        .collect();
    BLUEPRINTS
        .iter()
        .filter(|b| {
            let hay = normalize(&format!(
                "{} {} {} {}",
                b.name,
                b.group.label_it(),
                b.category.label_it(),
                b.keywords.join(" ")
            ));
            terms.iter().all(|t| hay.contains(t.as_str()))
        })
        .collect()
}

/// Builds a pre-configured draft from a blueprint.
pub fn apply(blueprint: &Blueprint, space_id: i64, today: NaiveDate) -> ItemDraft {
    let due = match blueprint.due_rule {
        DueRule::PickDate { months } => add_months(today, i32::try_from(months).unwrap_or(12)),
        DueRule::WarrantyFromPurchase => add_months(
            today,
            i32::try_from(blueprint.warranty_months.unwrap_or(24)).unwrap_or(24),
        ),
        DueRule::ReturnFromPurchase => {
            add_days(today, i64::from(blueprint.return_window_days.unwrap_or(30)))
        }
        DueRule::DaysFromToday(days) => add_days(today, i64::from(days)),
    };
    let mut draft = ItemDraft::new(space_id, blueprint.name, blueprint.category, due);
    draft.notice_period_days = blueprint.notice_period_days;
    draft.warranty_months = blueprint.warranty_months;
    draft.return_window_days = blueprint.return_window_days;
    draft.recurrence_type = blueprint.recurrence_type;
    draft.pack_flags = blueprint.pack_flags.to_vec();
    if matches!(
        blueprint.due_rule,
        DueRule::WarrantyFromPurchase | DueRule::ReturnFromPurchase
    ) {
        draft.purchase_date = Some(today);
    }
    if blueprint.id == "free_trial" {
        draft.amount_cents = Some(0);
    }
    draft
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashSet;

    #[test]
    fn catalogue_is_large_unique_and_valid() {
        assert!(BLUEPRINTS.len() >= 25);
        let ids: HashSet<_> = BLUEPRINTS.iter().map(|b| b.id).collect();
        assert_eq!(ids.len(), BLUEPRINTS.len());
        let today = NaiveDate::from_ymd_opt(2026, 12, 12).expect("date");
        for b in &BLUEPRINTS {
            let mut draft = apply(b, 1, today);
            if b.is_promo_cliff {
                draft.post_promo_amount_cents = Some(1_000);
            }
            assert!(draft.validate().is_ok(), "{} invalid", b.id);
            assert!(!b.rule.is_empty());
        }
        let groups: HashSet<_> = BLUEPRINTS.iter().map(|b| b.group).collect();
        assert_eq!(groups.len(), 7);
    }

    #[test]
    fn purchase_blueprints_compute_dates() {
        let today = NaiveDate::from_ymd_opt(2026, 12, 12).expect("date");
        let electronics = apply(by_id("electronics").expect("bp"), 1, today);
        assert_eq!(electronics.purchase_date, Some(today));
        assert_eq!(
            electronics.due_date,
            NaiveDate::from_ymd_opt(2028, 12, 12).expect("date")
        );
        assert_eq!(electronics.return_window_days, Some(14));
        let trial = apply(by_id("free_trial").expect("bp"), 1, today);
        assert_eq!(
            trial.due_date,
            NaiveDate::from_ymd_opt(2026, 12, 19).expect("date")
        );
        assert_eq!(trial.notice_period_days, 2);
        assert!(by_id("passport").expect("bp").requires_due_date());
    }

    #[test]
    fn search_is_accent_insensitive() {
        let hits: Vec<_> = search("identita").iter().map(|b| b.id).collect();
        assert!(hits.contains(&"identity_card"));
        assert!(search("RCA").iter().any(|b| b.id == "car_insurance"));
        assert_eq!(search("").len(), BLUEPRINTS.len());
    }
}
