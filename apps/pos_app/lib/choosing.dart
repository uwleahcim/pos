import 'menu.dart';

/// Writes into [choices] what a line leaves unsaid of a dish's [groups]: a question of which it says nothing has the
/// answer the dish comes with, for that is what the hub makes of it (docs/modifiers.md, "A question of which nothing is
/// said"), and so on down through the dishes chosen on it. What the line does say stands. [fillDefaults] is for a dish
/// of which nobody has said anything yet; this is for a line written elsewhere, as one of the website, which names only
/// what the customer picked.
void fillUnsaid(List<GroupDetail> groups, Choices choices) {
  for (final group in groups) {
    if (choices.selections[group.groupId]?.isEmpty ?? true) fillDefaults([group], choices);
  }
  for (final (dish, _) in choices.dishes(groups)) {
    fillUnsaid(dish.groups, choices.inside(dish.optionId));
  }
}

/// What a tap on an answer does to a line, wherever a dish's questions are asked with all their answers.
extension Choosing on Choices {
  /// [option] goes on the line in [group], or comes off where it is on it; where the group takes several of the same, one
  /// more of it goes on (its minus takes one off). One that was left off ("No duck sauce") is back where the dish comes
  /// with it, or has to have one, if there is room for it, and goes off the line otherwise. One that was sold out since
  /// it was picked only comes off (docs/eighty-six.md).
  void tap(GroupDetail group, OptionDetail option) {
    final id = option.optionId, on = selections[group.groupId] ?? const <String>[];
    final chosen = on.contains(id);
    if (chosen && prefixes[id] == 'no') {
      if (!option.available || (!option.isDefault && !(group.single && group.required))) {
        selections[group.groupId] = [...on]..remove(id);
      } else if (group.single || room(group)) {
        prefixes.remove(id);
      }
    } else if (group.single) {
      selections[group.groupId] = chosen && !group.required ? [] : [id];
    } else if (chosen && group.allowQuantity && option.available) {
      addOne(group, option);
    } else if (chosen) {
      selections[group.groupId] = [...on]..remove(id);
    } else if (room(group)) {
      selections[group.groupId] = [...on, id];
    }
    settle(group, off: id);
    _asItComes(group, option);
  }

  /// "No peanuts": [word] goes on [option], which has to be on the line in [group] for it to mean anything. The same word
  /// again takes it off and leaves the plain choice, or none where that is sold out. A full group takes no new one, and a
  /// "no" in it cannot turn back into one more.
  void mark(GroupDetail group, OptionDetail option, String word) {
    final id = option.optionId, on = selections[group.groupId] ?? const <String>[];
    final chosen = on.contains(id);
    if (!group.single && !room(group) && (!chosen || prefixes[id] == 'no')) return;
    if (prefixes[id] == word) {
      prefixes.remove(id);
      if (!option.available) selections[group.groupId] = [...on]..remove(id);
    } else {
      prefixes[id] = word;
    }
    if (!chosen) selections[group.groupId] = group.single ? [id] : [...on, id];
    settle(group, off: picked(group.groupId, id) ? null : id);
    _asItComes(group, option);
  }

  /// A dish chosen as a choice comes with its own defaults; what they leave open is asked right under it.
  void _asItComes(GroupDetail group, OptionDetail option) {
    if (option.groups.isEmpty || !picked(group.groupId, option.optionId) || nested.containsKey(option.optionId)) return;
    fillDefaults(option.groups, inside(option.optionId));
  }
}
