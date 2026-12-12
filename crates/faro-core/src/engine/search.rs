//! Instant, accent-insensitive full-text search over the vault, in Rust.
//! Every query term must match (prefix of a word, or substring for codes);
//! hits are ranked by field weight.

use serde::{Deserialize, Serialize};

use crate::domain::Item;
use crate::engine::nlp_parser::normalize;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchHit {
    pub item_id: i64,
    pub score: f32,
    pub matched_fields: Vec<String>,
}

struct Field<'a> {
    name: &'static str,
    weight: f32,
    text: String,
    /// Codes (serials, customer codes) match anywhere, not only at word starts.
    substring: bool,
    _item: &'a Item,
}

fn fields(item: &Item) -> Vec<Field<'_>> {
    let mut out = vec![
        Field {
            name: "title",
            weight: 3.0,
            text: normalize(&item.title),
            substring: false,
            _item: item,
        },
        Field {
            name: "category",
            weight: 1.0,
            text: normalize(item.category.label_it()),
            substring: false,
            _item: item,
        },
    ];
    let optional = [
        ("provider", 2.5, item.provider.as_deref(), false),
        ("serialNumber", 2.0, item.serial_number.as_deref(), true),
        ("customerCode", 2.0, item.customer_code.as_deref(), true),
        (
            "policyOrDocNumber",
            2.0,
            item.policy_or_doc_number.as_deref(),
            true,
        ),
        ("notes", 0.8, item.notes.as_deref(), false),
    ];
    for (name, weight, value, substring) in optional {
        if let Some(text) = value {
            out.push(Field {
                name,
                weight,
                text: normalize(text),
                substring,
                _item: item,
            });
        }
    }
    if !item.tags.is_empty() {
        out.push(Field {
            name: "tags",
            weight: 1.5,
            text: normalize(&item.tags.join(" ")),
            substring: false,
            _item: item,
        });
    }
    out
}

fn matches_term(field: &Field<'_>, term: &str) -> bool {
    if field.substring {
        return field.text.contains(term);
    }
    field
        .text
        .split(|c: char| !c.is_alphanumeric())
        .any(|word| word.starts_with(term))
}

/// Searches `items`; an empty query returns every item with score 0.
pub fn search(items: &[Item], query: &str) -> Vec<SearchHit> {
    let normalized = normalize(query);
    let terms: Vec<&str> = normalized.split_whitespace().collect();
    let mut hits: Vec<(SearchHit, &str)> = Vec::new();
    for item in items {
        let item_fields = fields(item);
        let mut score = 0.0;
        let mut matched: Vec<String> = Vec::new();
        let mut all_terms = true;
        for term in &terms {
            let mut term_hit = false;
            for field in &item_fields {
                if matches_term(field, term) {
                    term_hit = true;
                    score += field.weight * (term.len() as f32).sqrt();
                    if !matched.iter().any(|m| m == field.name) {
                        matched.push(field.name.to_owned());
                    }
                }
            }
            if !term_hit {
                all_terms = false;
                break;
            }
        }
        if all_terms {
            hits.push((
                SearchHit {
                    item_id: item.id,
                    score,
                    matched_fields: matched,
                },
                item.title.as_str(),
            ));
        }
    }
    hits.sort_by(|(a, ta), (b, tb)| {
        b.score
            .partial_cmp(&a.score)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| ta.cmp(tb))
            .then(a.item_id.cmp(&b.item_id))
    });
    hits.into_iter().map(|(hit, _)| hit).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::{Category, ItemDraft};
    use chrono::NaiveDate;

    fn item(id: i64, title: &str, provider: Option<&str>, serial: Option<&str>) -> Item {
        let mut draft = ItemDraft::new(
            1,
            title,
            Category::WarrantyReturn,
            NaiveDate::from_ymd_opt(2028, 1, 1).expect("date"),
        );
        draft.provider = provider.map(str::to_owned);
        draft.serial_number = serial.map(str::to_owned);
        draft.tags = vec!["casa".into()];
        Item::from_draft(id, draft, "2026-01-01T00:00:00Z")
    }

    #[test]
    fn ranks_title_over_tags_and_matches_codes() {
        let items = vec![
            item(1, "Lavatrice Bosch", Some("Bosch"), Some("WAX32EH0IT-889")),
            item(2, "Carta d'identità", None, None),
            item(3, "Cuffie Sony", Some("Sony"), Some("SN-5501-XM6")),
        ];
        let hits = search(&items, "bosch");
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].item_id, 1);
        assert!(hits[0].matched_fields.contains(&"title".to_owned()));
        assert_eq!(search(&items, "identita")[0].item_id, 2);
        assert_eq!(search(&items, "5501")[0].item_id, 3);
        assert_eq!(search(&items, "CUFFIE sony").len(), 1);
        assert!(search(&items, "cuffie bosch").is_empty());
        assert_eq!(search(&items, "").len(), 3);
        assert_eq!(search(&items, "casa").len(), 3);
    }
}
