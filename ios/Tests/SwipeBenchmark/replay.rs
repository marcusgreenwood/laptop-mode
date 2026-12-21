use std::io::{self, BufRead};
use std::time::Duration;
use super_swipe_type::{SwipePoint, swipe_orchestrator::SwipeOrchestrator};

fn main() {
    let mut model = SwipeOrchestrator::new_from_path("assets/en.tar").unwrap();
    for line in io::stdin().lock().lines() {
        let line = line.unwrap();
        let mut fields = line.split_whitespace();
        let target = fields.next().unwrap();
        let prev = fields.next().filter(|s| *s != "-").map(String::from);
        let mut path = Vec::new();
        while let Some(x) = fields.next() {
            let y = fields.next().unwrap();
            let t = fields.next().unwrap().parse().unwrap();
            path.push(SwipePoint::new(
                x.parse().unwrap(),
                y.parse().unwrap(),
                Duration::from_millis(t),
            ));
        }
        let words = model.predict(path, &prev).unwrap();
        let rank = words
            .iter()
            .take(3)
            .position(|w| w.word.eq_ignore_ascii_case(target));
        println!("{}", rank.map_or(0, |i| i + 1));
    }
}
