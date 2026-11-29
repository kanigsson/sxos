package body Reading_Settings
  with SPARK_Mode => On
is

   function Face_Hash (L : Font_Catalog.List; I : Font_Catalog.Index)
     return Unsigned_32
   is
      H : Unsigned_32 := 2166136261;
      C : Character;
   begin
      for K in 1 .. L.Faces (I).Last loop
         C := L.Faces (I).Name (K);
         if C in 'A' .. 'Z' then
            C := Character'Val (Character'Pos (C) + 32);
         end if;
         H := (H xor Unsigned_32 (Character'Pos (C))) * 16777619;
      end loop;
      return (if H = 0 then 1 else H);
   end Face_Hash;

   function Find_Face (L : Font_Catalog.List; H : Unsigned_32)
     return Font_Catalog.Count_Type is
   begin
      for I in 1 .. L.Count loop
         if Face_Hash (L, I) = H then
            return I;
         end if;
      end loop;
      return 0;
   end Find_Face;

end Reading_Settings;
