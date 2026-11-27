--  The reading text of an (X)HTML chapter: paragraphs separated by
--  Paragraph_Break, markup removed, entities decoded, runs of white space
--  collapsed to one space (except in pre, see Code_Mark).  Headings and
--  code blocks start with a mark (Heading_Mark, Code_Mark).  Block elements (p, div, headings, list items,
--  ...) and <br> end a paragraph; empty paragraphs are dropped.  The
--  contents of head, script, style and svg are skipped.  CSS is ignored,
--  and so are images, except a greyscale PGM image given with its size
--  (see Image_Mark).  Soft hyphens (U+00AD) are kept: they are where
--  the layout may hyphenate a word.
with Interfaces;

package Xhtml_Text
  with SPARK_Mode => On
is
   Paragraph_Break : constant Character := ASCII.LF;

   --  A paragraph may start with a mark saying what it is (the layout sets
   --  it apart, and does not draw the mark): a heading (h1 .. h6), or a
   --  code block (pre).  A code block is one paragraph whose lines are
   --  separated by Code_Break; its spaces are kept as they are, not
   --  collapsed.  The marks never occur in other text: Convert drops
   --  control characters.
   Heading_Mark : constant Character := ASCII.DC1;
   Code_Mark    : constant Character := ASCII.DC2;
   Code_Break   : constant Character := ASCII.VT;

   --  An image: <img src="....pgm" width="W" height="H"> (the size in
   --  pixels, digits only) is a paragraph of its own, Image_Mark followed
   --  by "H W src", src as the attribute gives it.  An image of any other
   --  kind, or without its size, is left out like any other markup.
   Image_Mark   : constant Character := ASCII.DC3;

   --  An element's id (or an <a>'s name) and where in the text its
   --  content starts: the target of a link "chapter.xhtml#Id".  The id is
   --  kept as a hash (Id_Hash) only.
   type Anchor is record
      Hash   : Interfaces.Unsigned_32 := 0;
      Offset : Positive := 1;
   end record;
   type Anchor_Array is array (Positive range <>) of Anchor;

   --  FNV-1a over the id's bytes.
   function Id_Hash (Id : String) return Interfaces.Unsigned_32;

   --  The text is never longer than the markup it came from, so an Output
   --  as long as Input always suffices; a shorter one truncates.
   procedure Convert
     (Input  : String;
      Output : out String;
      Last   : out Natural)
     with Pre  => Output'First = 1
                  and then Output'Last in 0 .. Natural'Last - 1,
          Post => Last <= Output'Last;

   --  The same, also recording the anchors: Anchors (1 .. Count), in
   --  document order.  An anchor's Offset is the first character of the
   --  text after it (skipping the break or space before that text), at
   --  most Last + 1 (Last = 0: 1).  Anchors past Anchors'Length are
   --  dropped.
   procedure Convert
     (Input   : String;
      Output  : out String;
      Last    : out Natural;
      Anchors : out Anchor_Array;
      Count   : out Natural)
     with Pre  => Output'First = 1
                  and then Output'Last in 0 .. Natural'Last - 1
                  and then Anchors'First = 1,
          Post => Last <= Output'Last and then Count <= Anchors'Length
                  and then (for all K in 1 .. Count
                            => Anchors (K).Offset <= Last + 1);
end Xhtml_Text;
