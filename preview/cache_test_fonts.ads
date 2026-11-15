with Truetype;

--  Small sfnt fixture: an empty .notdef and a rectangular glyph (index 1).
--  Built in memory so cache edge cases need neither a card nor font tools.
package Cache_Test_Fonts is
   function Rectangle (Width, Height : Positive) return Truetype.Data_Ref;
end Cache_Test_Fonts;
