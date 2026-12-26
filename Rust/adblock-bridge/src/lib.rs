use adblock::lists::{FilterSet, ParseOptions};
use std::ffi::{CStr, CString};
use std::os::raw::c_char;

const INERT_FALLBACK_JSON: &str = r#"[{"trigger":{"url-filter":"^https://adblock-noop\\.invalid/$"},"action":{"type":"ignore-previous-rules"}}]"#;
const BRIDGE_VERSION: &[u8] = b"adblock-bridge/0.1.0 (adblock-rust)\0";

fn convert_rules_impl(rules_text: &str) -> String {
    let mut filter_set = FilterSet::new(true);
    filter_set.add_filter_list(rules_text.to_string(), ParseOptions::default());

    match filter_set.into_content_blocking() {
        Ok((cb_rules, _filters_used)) => {
            if cb_rules.is_empty() {
                return INERT_FALLBACK_JSON.to_string();
            }
            match serde_json::to_string(&cb_rules) {
                Ok(json) if !json.is_empty() && json != "[]" => json,
                _ => INERT_FALLBACK_JSON.to_string(),
            }
        }
        Err(_) => INERT_FALLBACK_JSON.to_string(),
    }
}

#[no_mangle]
pub extern "C" fn adblock_bridge_convert_rules(rules_utf8: *const c_char) -> *mut c_char {
    if rules_utf8.is_null() {
        return CString::new(INERT_FALLBACK_JSON)
            .map(CString::into_raw)
            .unwrap_or(std::ptr::null_mut());
    }

    let c_str = unsafe { CStr::from_ptr(rules_utf8) };
    let rules_text = match c_str.to_str() {
        Ok(s) => s,
        Err(_) => {
            return CString::new(INERT_FALLBACK_JSON)
                .map(CString::into_raw)
                .unwrap_or(std::ptr::null_mut());
        }
    };

    let json = convert_rules_impl(rules_text);
    CString::new(json)
        .or_else(|_| CString::new(INERT_FALLBACK_JSON))
        .map(CString::into_raw)
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn adblock_bridge_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

#[no_mangle]
pub extern "C" fn adblock_bridge_version() -> *const c_char {
    BRIDGE_VERSION.as_ptr() as *const c_char
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn converts_basic_youtube_ad_rules() {
        let input = "||doubleclick.net^\n||googlesyndication.com^\n||youtube.com/pagead/\n";
        let out = convert_rules_impl(input);
        println!("OUTPUT: {}", out);
        assert!(out.contains("doubleclick"));
        assert!(out.contains("block"));
    }

    #[test]
    fn empty_rules_produce_inert_fallback() {
        let out = convert_rules_impl("! comment only\n");
        assert_eq!(out, INERT_FALLBACK_JSON);
    }
}
