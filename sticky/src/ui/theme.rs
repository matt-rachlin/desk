//! Colour and font styling, derived entirely from configuration.
//!
//! Flashing swaps the two configured colours rather than hardcoding black and
//! yellow, so a custom theme inverts correctly.

use crate::config::{Colors, Config};
use crate::state::FlashPhase;

/// The pair of colours to paint for a given phase.
pub fn palette(colors: Colors, phase: FlashPhase) -> (String, String) {
    let (bg, fg) = match phase {
        FlashPhase::Normal => (colors.background, colors.foreground),
        FlashPhase::Inverted => (colors.foreground, colors.background),
    };
    (bg.to_css(), fg.to_css())
}

/// The stylesheet for the current phase.
pub fn stylesheet(config: &Config, phase: FlashPhase) -> String {
    let (bg, fg) = palette(config.colors(), phase);

    // "system" means: say nothing, and let GTK resolve the desktop UI font
    // through its own settings and fontconfig.
    let font_family = if config.appearance.font_family.eq_ignore_ascii_case("system") {
        String::new()
    } else {
        format!(
            "  font-family: \"{}\";\n",
            escape_css_string(&config.appearance.font_family)
        )
    };

    format!(
        "window.sticky,\n\
         window.sticky > * {{\n\
        \x20 background-color: {bg};\n\
         }}\n\
         textview.sticky-note,\n\
         textview.sticky-note text {{\n\
        \x20 background-color: {bg};\n\
        \x20 color: {fg};\n\
        \x20 caret-color: {fg};\n\
         }}\n\
         textview.sticky-note {{\n\
         {font_family}\
        \x20 font-size: {size}px;\n\
         }}\n\
         textview.sticky-note text selection {{\n\
        \x20 background-color: {fg};\n\
        \x20 color: {bg};\n\
         }}\n",
        size = config.appearance.font_size,
    )
}

/// Extra pixels below each line, from the `line_spacing` multiplier.
pub fn line_spacing_pixels(config: &Config) -> i32 {
    let extra = config.appearance.font_size as f32 * (config.appearance.line_spacing - 1.0);
    extra.round().max(0.0) as i32
}

/// Quote a font family safely for a CSS string literal.
fn escape_css_string(s: &str) -> String {
    s.chars()
        .filter(|c| !c.is_control())
        .flat_map(|c| {
            if c == '"' || c == '\\' {
                vec!['\\', c]
            } else {
                vec![c]
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::Rgb;

    fn cfg() -> Config {
        Config::default()
    }

    #[test]
    fn inverting_swaps_the_configured_colours() {
        let colors = Colors {
            background: Rgb::parse("#D4B013").unwrap(),
            foreground: Rgb::parse("#000000").unwrap(),
        };
        assert_eq!(
            palette(colors, FlashPhase::Normal),
            ("#d4b013".to_string(), "#000000".to_string())
        );
        assert_eq!(
            palette(colors, FlashPhase::Inverted),
            ("#000000".to_string(), "#d4b013".to_string())
        );
    }

    #[test]
    fn inversion_is_not_hardcoded_to_yellow_and_black() {
        let mut c = cfg();
        c.appearance.background = "#112233".into();
        c.appearance.foreground = "#ffeedd".into();
        let inverted = stylesheet(&c, FlashPhase::Inverted);
        assert!(inverted.contains("background-color: #ffeedd"), "{inverted}");
        assert!(inverted.contains("color: #112233"), "{inverted}");
    }

    #[test]
    fn system_font_emits_no_family_so_gtk_resolves_it() {
        let c = cfg();
        assert_eq!(c.appearance.font_family, "system");
        assert!(!stylesheet(&c, FlashPhase::Normal).contains("font-family"));
    }

    #[test]
    fn an_explicit_family_is_emitted_and_escaped() {
        let mut c = cfg();
        c.appearance.font_family = "IBM Plex Sans".into();
        assert!(stylesheet(&c, FlashPhase::Normal).contains("font-family: \"IBM Plex Sans\""));

        c.appearance.font_family = "Ev\"il".into();
        let css = stylesheet(&c, FlashPhase::Normal);
        assert!(css.contains(r#"font-family: "Ev\"il""#), "{css}");
    }

    #[test]
    fn line_spacing_maps_to_pixels_below_lines() {
        let mut c = cfg();
        c.appearance.font_size = 16;
        c.appearance.line_spacing = 1.15;
        assert_eq!(line_spacing_pixels(&c), 2);
        c.appearance.line_spacing = 1.0;
        assert_eq!(line_spacing_pixels(&c), 0);
        c.appearance.line_spacing = 2.0;
        assert_eq!(line_spacing_pixels(&c), 16);
    }
}
