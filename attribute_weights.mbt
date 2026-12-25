///|
/// Header weights indexed by exact attribute name at each schema level. A
/// missing entry means one. Pass a fresh tree on input, reuse it on output.
pub(all) struct AttributeWeights {
  by_name : Map[String, Double]
  children : Map[String, AttributeWeights]
}

///|
pub fn AttributeWeights::new() -> AttributeWeights {
  { by_name: {}, children: {}, }
}

///|
fn AttributeWeights::empty(self : AttributeWeights) -> Bool {
  self.by_name.is_empty() && self.children.is_empty()
}

///|
fn AttributeWeights::commit(
  self : AttributeWeights,
  target : AttributeWeights?,
) -> Unit raise ArffError {
  match target {
    None =>
      if !self.empty() {
        raise Unsupported(
          "attribute weights require a fresh AttributeWeights via weights=",
        )
      }
    Some(tree) => {
      if !tree.empty() {
        raise Invalid("attribute weight destination must be empty")
      }
      for name, weight in self.by_name {
        tree.by_name[name] = weight
      }
      for name, child in self.children {
        tree.children[name] = child
      }
    }
  }
}
