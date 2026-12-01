//! Configuration: first-run creation, defaults, and failing safely.

mod support;

use sticky::config::{Config, DEFAULT_CONFIG};
use support::Sandbox;

#[test]
fn first_run_writes_a_default_config_that_reloads_identically() {
    let sandbox = Sandbox::new("first-run");
    let path = sandbox.config_file();
    assert!(!path.exists());

    let created = Config::load_or_create(&path).expect("first run succeeds");
    assert!(
        path.exists(),
        "a default config file should have been written"
    );
    assert_eq!(created, Config::default());

    let reloaded = Config::load_or_create(&path).expect("second run succeeds");
    assert_eq!(reloaded, created);
}

#[test]
fn the_written_default_is_the_documented_one() {
    let sandbox = Sandbox::new("default-body");
    let path = sandbox.config_file();
    Config::load_or_create(&path).unwrap();
    assert_eq!(std::fs::read_to_string(&path).unwrap(), DEFAULT_CONFIG);
}

#[test]
fn a_partial_config_keeps_defaults_for_everything_it_omits() {
    let sandbox = Sandbox::new("partial");
    sandbox.write_config("[appearance]\nbackground = \"#112233\"\n");

    let cfg = Config::load_or_create(&sandbox.config_file()).unwrap();
    assert_eq!(cfg.appearance.background, "#112233");
    assert_eq!(
        cfg.appearance.foreground,
        Config::default().appearance.foreground
    );
    assert_eq!(cfg.window.width, Config::default().window.width);
    assert_eq!(cfg.attention.flash_interval_ms, 500);
}

#[test]
fn an_invalid_explicit_value_is_an_error_with_a_useful_message() {
    let sandbox = Sandbox::new("invalid");
    sandbox.write_config("[attention]\nflash_interval_ms = -20\n");

    let err = Config::load_or_create(&sandbox.config_file()).unwrap_err();
    let msg = err.to_string();
    assert!(msg.contains("invalid configuration"), "{msg}");
    assert!(msg.contains("attention.flash_interval_ms"), "{msg}");
    assert!(msg.contains("must be >= 100"), "{msg}");
}

#[test]
fn an_invalid_value_is_never_silently_replaced_by_its_default() {
    let sandbox = Sandbox::new("no-substitute");
    sandbox.write_config("[appearance]\nforeground = \"chartreuse\"\n");
    assert!(
        Config::load_or_create(&sandbox.config_file()).is_err(),
        "a malformed colour must fail startup, not fall back to the default"
    );
}

#[test]
fn a_typo_in_a_key_is_reported_rather_than_ignored() {
    let sandbox = Sandbox::new("typo");
    sandbox.write_config("[storage]\nautosave_delay = 250\n");
    let err = Config::load_or_create(&sandbox.config_file()).unwrap_err();
    assert!(err.to_string().contains("invalid configuration"), "{err}");
}

#[test]
fn custom_colours_survive_the_round_trip_to_css_values() {
    let sandbox = Sandbox::new("colors");
    sandbox.write_config("[appearance]\nbackground = \"#123\"\nforeground = \"#ABCDEF\"\n");
    let cfg = Config::load_or_create(&sandbox.config_file()).unwrap();
    let colors = cfg.colors();
    assert_eq!(colors.background.to_css(), "#112233");
    assert_eq!(colors.foreground.to_css(), "#abcdef");
}

#[test]
fn limits_must_be_internally_consistent() {
    let sandbox = Sandbox::new("limits");
    sandbox.write_config("[limits]\nmax_append_bytes = 100000\nmax_note_bytes = 1000\n");
    let err = Config::load_or_create(&sandbox.config_file()).unwrap_err();
    assert!(err.to_string().contains("limits.max_note_bytes"), "{err}");
}
