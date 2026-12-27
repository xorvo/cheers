/// Check the original spelling as well as the parsed URL. Browsers can repair
/// malformed links such as "https:///host" or strip embedded newlines.
pub fn valid_web_link(value: &str) -> bool {
    if value.len() > 2048
        || value
            .chars()
            .any(|c| c.is_whitespace() || c.is_control() || c == '\\')
    {
        return false;
    }
    let Some((scheme, rest)) = value.split_once("://") else {
        return false;
    };
    let authority = rest.split(['/', '?', '#']).next().unwrap_or_default();
    (scheme.eq_ignore_ascii_case("https") || scheme.eq_ignore_ascii_case("http"))
        && !authority.is_empty()
        && !authority.contains('@')
        && url::Url::parse(value).is_ok_and(|url| url.has_host())
}
