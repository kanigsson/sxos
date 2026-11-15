with Interfaces; use Interfaces;
with Bytes;
with Font_Buffers;

package body Cache_Test_Fonts is
   function Rectangle (Width, Height : Positive) return Truetype.Data_Ref is
      Data : Bytes.Byte_Array_Access :=
        new Bytes.Byte_Array'(0 .. 319 => 0);
      H : Truetype.Data_Ref;
      Ok : Boolean;
      procedure U16 (At_Byte : Natural; Value : Integer) is
         V : constant Natural := Value mod 65_536;
      begin
         Data (At_Byte) := Unsigned_8 (V / 256);
         Data (At_Byte + 1) := Unsigned_8 (V mod 256);
      end U16;
      procedure U32 (At_Byte : Natural; Value : Unsigned_32) is
      begin
         for B in 0 .. 3 loop
            Data (At_Byte + B) :=
              Unsigned_8 (Shift_Right (Value, 24 - B * 8) and 255);
         end loop;
      end U32;
      procedure Table (N : Natural; Tag : String; Offset, Length : Natural) is
         P : constant Natural := 12 + N * 16;
      begin
         for I in 0 .. 3 loop
            Data (P + I) := Character'Pos (Tag (Tag'First + I));
         end loop;
         U32 (P + 8, Unsigned_32 (Offset));
         U32 (P + 12, Unsigned_32 (Length));
      end Table;
   begin
      U32 (0, 16#0001_0000#);
      U16 (4, 7);
      Table (0, "head", 128, 54);
      Table (1, "maxp", 184, 6);
      Table (2, "hhea", 192, 36);
      Table (3, "hmtx", 228, 4);
      Table (4, "loca", 232, 12);
      Table (5, "glyf", 244, 34);
      Table (6, "cmap", 280, 40);
      U16 (128 + 18, 256); -- unitsPerEm
      U16 (128 + 50, 1);   -- long loca offsets
      U16 (184 + 4, 2);    -- glyph count
      U16 (192 + 4, Height);
      U16 (192 + 34, 1);   -- one shared advance
      U16 (228, Width + 4);
      U32 (232 + 8, 34);   -- empty glyph 0; glyph 1 occupies all of glyf
      U16 (244, 1);        -- one contour
      U16 (244 + 6, Width);
      U16 (244 + 8, Height);
      U16 (244 + 10, 3);   -- last point index
      for I in 0 .. 3 loop
         Data (244 + 14 + I) := 1; -- on-curve, signed 16-bit deltas
      end loop;
      U16 (244 + 20, Width);
      U16 (244 + 24, -Width);
      U16 (244 + 30, Height);
      U16 (280 + 2, 1);    -- one cmap encoding record
      U16 (280 + 4, 3);    -- Windows Unicode full repertoire
      U16 (280 + 6, 10);
      U32 (280 + 8, 12);
      U16 (292, 12);       -- cmap format 12
      U32 (292 + 4, 28);
      U32 (292 + 12, 1);   -- one group, mapping A to glyph 1
      U32 (292 + 16, 65);
      U32 (292 + 20, 65);
      U32 (292 + 24, 1);
      Font_Buffers.Adopt (Data, H, Ok);
      pragma Assert (Ok);
      return H;
   end Rectangle;
end Cache_Test_Fonts;
