use std::default;

use godot::classes::{Area2D, IArea2D};
use godot::meta::ToGodot;
use godot::prelude::*;
use godot::{
    classes::{class_macros::private::virtuals::Xrvrs::Gd, CharacterBody2D, INode, Node},
    register::{godot_api, GodotClass},
};

use crate::booster::Effect::Reload;

#[derive(GodotClass)]
#[class(base=Area2D)]
pub struct Booster {
    #[export]
    shield_scene: Option<Gd<PackedScene>>,
    effect: Effect,
    base: Base<Area2D>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Effect {
    #[default]
    Blind,
    Reload,
    Speed,
    Slow,
    Immortal,
    PermanentSpeed,
    BulletSpread,
    Dash,
    Sniper,
    Critical,
    OneShot,
}

#[godot_api]
impl IArea2D for Booster {
    fn init(base: Base<Area2D>) -> Self {
        Self {
            shield_scene: None,
            effect: Effect::default(),
            base,
        }
    }
}

#[godot_api]
impl Booster {
    #[func]
    fn apply_effect(&mut self, mut target: Gd<CharacterBody2D>) {
        match self.effect {
            Effect::Blind => {
                // i have no idea how to implement this, so for now we just ignore it
                godot_print!("Blind effect applied!");
            }

            Effect::Immortal => {
                const SHIELD_SECONDS: f64 = 5.0;

                if let Some(mut existing) = target.get_node_or_null("Shield") {
                    existing.call("refresh_duration", &[SHIELD_SECONDS.to_variant()]);
                } else {
                    let Some(scene) = self.shield_scene.as_ref() else {
                        return;
                    };
                    let Some(mut shield) = scene.try_instantiate_as::<Area2D>() else {
                        godot_error!("Could not instantiate shield scene");
                        return;
                    };
                    shield.set_name("Shield");

                    shield.set_position(Vector2::ZERO);
                    shield.call("refresh_duration", &[SHIELD_SECONDS.to_variant()]);
                    target.call_deferred(
                        "add_child",
                        &[shield.clone().upcast::<Node>().to_variant()],
                    );
                }
                if target.has_method("set_immortal_visual") {
                    target.call("set_immortal_visual", &[true.to_variant()]);
                    godot_print!("Immortal effect applied!");
                } else {
                    godot_error!(
                        "Immortal booster target does not implement set_immortal_visual"
                    );
                }
            }

            Effect::Reload => {
                const RELOAD_AMMO: i64 = 20;

                if let Some(mut weapon) = target.get_node_or_null("HeadPivot/WeaponMuzzle") {
                    weapon.call("add_ammo", &[RELOAD_AMMO.to_variant()]);
                    godot_print!("Reload effect applied: added {RELOAD_AMMO} ammo.");
                } else {
                    godot_error!("Could not find the player's weapon to reload");
                }
            }

            Effect::Slow => {
                let speed = target.get("move_speed").to::<f64>();
                target.set("move_speed", &(speed * 1.5).to_variant());
                godot_print!("Slow effect applied!");
            }

            Effect::Speed => {
                const SPEED_SECONDS: f64 = 5.0;
                const SPEED_MULTIPLIER: f64 = 1.5;

                if target.has_method("apply_timed_speed_boost") {
                    target.call(
                        "apply_timed_speed_boost",
                        &[
                            SPEED_SECONDS.to_variant(),
                            SPEED_MULTIPLIER.to_variant(),
                        ],
                    );
                    godot_print!("Speed effect applied for {SPEED_SECONDS} seconds!");
                } else {
                    godot_error!("Target does not support timed speed boosts");
                }
            }

            Effect::PermanentSpeed => {
                target.call("apply_permanent_speed_upgrade", &[1.1.to_variant()]);
                godot_print!("Permanent speed upgrade applied!");
            }

            Effect::BulletSpread => {
                if let Some(mut weapon) = target.get_node_or_null("HeadPivot/WeaponMuzzle") {
                    weapon.call("upgrade_spread_shot", &[]);
                    godot_print!("Permanent spread-shot upgrade applied!");
                } else {
                    godot_error!("Could not find the player's weapon for spread upgrade");
                }
            }

            Effect::Dash => {
                target.call("unlock_dash", &[]);
                godot_print!("Permanent dash upgrade applied! Press Space to dash.");
            }

            Effect::Sniper => {
                if let Some(mut weapon) = target.get_node_or_null("HeadPivot/WeaponMuzzle") {
                    weapon.call("upgrade_sniper", &[]);
                    godot_print!("Permanent sniper upgrade applied!");
                } else {
                    godot_error!("Could not find the player's weapon for sniper upgrade");
                }
            }

            Effect::Critical => {
                if let Some(mut weapon) = target.get_node_or_null("HeadPivot/WeaponMuzzle") {
                    weapon.call("upgrade_critical_chance", &[]);
                    godot_print!("Permanent critical-hit upgrade applied!");
                } else {
                    godot_error!("Could not find the player's weapon for critical upgrade");
                }
            }

            Effect::OneShot => {
                if let Some(mut weapon) = target.get_node_or_null("HeadPivot/WeaponMuzzle") {
                    weapon.call("upgrade_one_shot_chance", &[]);
                    godot_print!("Permanent one-shot upgrade applied!");
                } else {
                    godot_error!("Could not find the player's weapon for one-shot upgrade");
                }
            }
        }
    }

    #[func]
    fn set_effect(&mut self, effect_id: i64) {
        self.effect = match effect_id {
            0 => Effect::Blind,
            1 => Effect::Reload,
            2 => Effect::Speed,
            3 => Effect::Slow,
            4 => Effect::Immortal,
            5 => Effect::PermanentSpeed,
            6 => Effect::BulletSpread,
            7 => Effect::Dash,
            8 => Effect::Sniper,
            9 => Effect::Critical,
            10 => Effect::OneShot,
            _ => {
                godot_error!("Booster received unknown effect ID: {effect_id}");
                return;
            }
        };
    }
}

impl Effect {
    pub(crate) fn id(self) -> i64 {
        match self {
            Effect::Blind => 0,
            Effect::Reload => 1,
            Effect::Speed => 2,
            Effect::Slow => 3,
            Effect::Immortal => 4,
            Effect::PermanentSpeed => 5,
            Effect::BulletSpread => 6,
            Effect::Dash => 7,
            Effect::Sniper => 8,
            Effect::Critical => 9,
            Effect::OneShot => 10,
        }
    }
}
