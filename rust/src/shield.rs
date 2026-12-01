use godot::classes::{Area2D, IArea2D, Node};
use godot::prelude::*;

#[derive(GodotClass)]
#[class(base=Area2D)]
struct Shield {
    timer: f64,
    base: Base<Area2D>,
}

#[godot_api]
impl IArea2D for Shield {
    fn init(base: Base<Area2D>) -> Self {
        Self { timer: 50.0, base }
    }
    fn process(&mut self, delta: f64) {
        self.timer -= delta;
        if self.timer <= 0.0 {
            if let Some(mut player) = self.base().get_parent() {
                if player.has_method("set_immortal_visual") {
                    player.call("set_immortal_visual", &[false.to_variant()]);
                }
            }
            self.base_mut().queue_free();
            return;
        }

        for mut body in self.base().get_overlapping_bodies().iter_shared() {
            if body.has_method("_check_player_body") {
                body.queue_free();
            }
        }
    }
}

#[godot_api]
impl Shield {
    // will considered implemented this if i know how to implement it in rust lol
    #[func]
    fn take_damage(&mut self, _damage: i64, _instant_kill: bool, _source: Option<Gd<Node>>) {}

    #[func]
    fn refresh_duration(&mut self, second: f64) {
        self.timer = second.max(0.0);
    }
}
