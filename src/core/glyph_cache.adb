with Interfaces; use Interfaces;

with Truetype.Raster;

--  Heap storage is owned by this package; clients only borrow it inside
--  the draw operations. No address overlays or unchecked access are needed.
package body Glyph_Cache
  with SPARK_Mode => On,
       Refined_State => (State => (Pool, Table, Used, Count, Cov, Fonts))
is
   package TR renames Truetype.Raster;

   --  Enough for the glyphs of several sizes of a Latin face: a 30 px
   --  glyph takes about 100 bytes.
   Pool_Size : constant := 256 * 1024;
   Slots     : constant := 2048;              --  a power of two
   Max_Count : constant := Slots * 3 / 4;     --  keep probe chains short

   type Byte_Array is array (Natural range 0 .. Pool_Size - 1) of Unsigned_8
     with Default_Component_Value => 0;
   type Pool_Access is not null access Byte_Array;
   subtype Slot_Index is Natural range 0 .. Slots - 1;
   subtype Extent is Natural range 0 .. TR.Max_Size;
   subtype Bearing is Integer range -TR.Max_Reach_Px .. TR.Max_Reach_Px;

   --  The faces with glyphs in the cache: the interface face, the reading
   --  face, the fallback face and the code face, drawn on the same screen.
   Max_Fonts : constant := 4;
   subtype Font_Slot is Positive range 1 .. Max_Fonts;

   type Entry_Type is record
      Used     : Boolean := False;
      Face     : Font_Slot := 1;
      G        : Natural := 0;
      Size     : Positive := 1;
      Gain     : Positive := 1;
      Threshold : Positive := 1;
      Grey     : Boolean := False;   --  2 bpp levels, not 1 bpp
      W, H     : Extent := 0;
      X_Off    : Bearing := 0;
      Y_Off    : Bearing := 0;
      Adv      : Natural := 0;
      Offset   : Natural range 0 .. Pool_Size := 0;   --  first byte of the bitmap in Pool
   end record
     with Dynamic_Predicate =>
       Offset + (if Grey then (W + 3) / 4 else (W + 7) / 8) * H <= Pool_Size;

   type Entry_Array is array (Slot_Index) of Entry_Type;
   type Table_Access is not null access Entry_Array;

   Pool  : Pool_Access := new Byte_Array;
   Table : Table_Access := new Entry_Array;
   Used  : Natural range 0 .. Pool_Size := 0;   --  bytes of Pool in use
   Count : Natural range 0 .. Max_Count := 0;   --  entries in use

   --  Scratch coverage for the one glyph being rendered; 128 x 128 covers
   --  glyphs up to about 110 px.
   Cell : constant := 128;
   Cov  : TR.Coverage_Array (0 .. Cell * Cell - 1) := (others => 0);

   type Font_Entry is record
      Used : Boolean := False;
      Font : Truetype.Font;
   end record;

   Fonts : array (Font_Slot) of Font_Entry;

   procedure Reset
     with Post => Used = 0 and then Count = 0
       and then (for all E of Table.all => not E.Used)
   is
   begin
      --  A loop, not an aggregate: GNAT may build an aggregate of the
      --  whole table as a temporary on the (64 KB) stack.
      for I in Slot_Index loop
         Table (I).Used := False;
         pragma Loop_Invariant
           (for all J in Slot_Index'First .. I => not Table (J).Used);
      end loop;
      Used := 0;
      Count := 0;
   end Reset;

   procedure Drop is
   begin
      Reset;
      for S in Font_Slot loop
         Fonts (S) := (Used => False, Font => <>);
      end loop;
   end Drop;

   --  F's slot.  A face not in the cache takes a free slot; when there is
   --  none, the cache starts afresh with F alone.
   function Slot_Of (F : Truetype.Font) return Font_Slot
     with Side_Effects
   is
      Same : Boolean;
   begin
      for S in Font_Slot loop
         if Fonts (S).Used then
            Same := Truetype.Identity.Same_Face (Fonts (S).Font, F);
            if Same then
               return S;
            end if;
         end if;
      end loop;
      for S in Font_Slot loop
         if not Fonts (S).Used then
            Fonts (S) := (Used => True, Font => F);
            return S;
         end if;
      end loop;
      Drop;
      Fonts (1) := (Used => True, Font => F);
      return 1;
   end Slot_Of;

   function Hash (Face : Font_Slot; G, Size, Gain : Natural; Grey : Boolean)
     return Slot_Index
   is
      H : constant Unsigned_32 :=
        Unsigned_32 (G) * 2654435761
        xor Unsigned_32 (Size) * 40503
        xor Unsigned_32 (Gain) * 97
        xor Unsigned_32 (Face) * 2246822519
        xor (if Grey then 16#5bd1_e995# else 0);
   begin
      return Natural (Shift_Right (H, 8) and (Slots - 1));
   end Hash;

   --  The level (0 white .. 3 black) of coverage C in grey text.
   function Level (C : Unsigned_8) return Unsigned_8 is
     (if C >= Black_Min then 3
      elsif C >= Dark_Min then 2
      elsif C >= Light_Min then 1
      else 0);

   --  Rasterise glyph G into slot S: 1 bpp, a pixel set when its coverage
   --  reaches Threshold, or 2 bpp levels (MSB first) when Grey.
   procedure Fill (S : in out Slot_Index; Face : Font_Slot;
                   F : Truetype.Font; G : Natural;
                   Size, Gain, Threshold : Positive; Grey : Boolean)
     with Pre => Count < Max_Count,
          Post => Table (S).Grey = Grey
   is
      W, H, Adv : Natural;
      XO, YO    : Integer;
      Ok        : Boolean;
      Stride    : Natural;
   begin
      TR.Render (F, G, Size, W, H, XO, YO, Adv, Cov, Ok, Gain => Gain);
      if not Ok then
         W := 0;
         H := 0;
         Adv := TR.Advance_Px (F, G, Size);
      end if;
      Stride := (if Grey then (W + 3) / 4 else (W + 7) / 8);
      --  Packed rows are rounded separately, so W * H / 4 is not an
      --  upper bound for a grey bitmap. Reserve its exact stored length.
      if Used > Pool_Size - Stride * H then
         Reset;
         S := Hash (Face, G, Size, Gain, Grey);
      end if;
      Table (S) := (Used => True, Face => Face, G => G, Size => Size,
                    Gain => Gain, Threshold => Threshold, Grey => Grey,
                    W => W, H => H, X_Off => XO, Y_Off => YO, Adv => Adv,
                    Offset => Used);
      if Grey then
         for Row in 0 .. H - 1 loop
            for B in 0 .. Stride - 1 loop
               declare
                  Bits : Unsigned_8 := 0;
               begin
                  for K in 0 .. 3 loop
                     if B * 4 + K < W then
                        Bits := Bits or Shift_Left
                          (Level (Cov (Row * W + B * 4 + K)), 6 - 2 * K);
                     end if;
                  end loop;
                  Pool (Used + Row * Stride + B) := Bits;
               end;
            end loop;
         end loop;
         Used := Used + Stride * H;
         Count := Count + 1;
         return;
      end if;
      for Row in 0 .. H - 1 loop
         for B in 0 .. Stride - 1 loop
            declare
               Bits : Unsigned_8 := 0;
            begin
               for K in 0 .. 7 loop
                  if B * 8 + K < W
                    and then Natural (Cov (Row * W + B * 8 + K)) >= Threshold
                  then
                     Bits := Bits or Shift_Right (Unsigned_8'(16#80#), K);
                  end if;
               end loop;
               Pool (Used + Row * Stride + B) := Bits;
            end;
         end loop;
      end loop;
      Used := Used + Stride * H;
      Count := Count + 1;
   end Fill;

   --  The slot holding glyph G of F at Size and Gain, in the depth Grey
   --  asks for, rasterised now if it is not in the cache.
   function Find
     (F : Truetype.Font; G : Natural; Size, Gain, Threshold : Positive;
      Grey : Boolean) return Slot_Index
     with Side_Effects,
          Post => Table (Find'Result).Grey = Grey
   is
      Face : Font_Slot;
      S : Slot_Index;
      Remaining : Natural := Slots;
   begin
      Face := Slot_Of (F);
      S := Hash (Face, G, Size, Gain, Grey);
      while Remaining > 0 and then Table (S).Used
        and then not (Table (S).Face = Face and then Table (S).G = G
                      and then Table (S).Size = Size
                      and then Table (S).Gain = Gain
                      and then Table (S).Grey = Grey
                      and then Table (S).Threshold = Threshold)
      loop
         pragma Loop_Variant (Decreases => Remaining);
         Remaining := Remaining - 1;
         S := (S + 1) mod Slots;
      end loop;
      if Remaining = 0 then
         Reset;
         S := Hash (Face, G, Size, Gain, Grey);
      end if;

      if not Table (S).Used then
         if Count >= Max_Count then
            Reset;
            S := Hash (Face, G, Size, Gain, Grey);
         end if;
         Fill (S, Face, F, G, Size, Gain, Threshold, Grey);
      end if;
      return S;
   end Find;

   procedure Draw
     (Fr        : in out Mono_Frame.Frame;
      F         : Truetype.Font;
      G         : Natural;
      Size      : Positive;
      Gain      : Positive;
      Threshold : Natural;
      X         : Integer;
      Baseline  : Integer;
      Black     : Boolean;
      Adv       : out Natural)
   is
      S : Slot_Index;
   begin
      S := Find (F, G, Size, Gain, Positive'Max (1, Threshold), Grey => False);
      declare
         E      : constant Entry_Type := Table (S);
         Stride : constant Natural := (E.W + 7) / 8;
         Left   : constant Long_Long_Integer :=
           Long_Long_Integer (X) + Long_Long_Integer (E.X_Off);
         Top    : constant Long_Long_Integer :=
           Long_Long_Integer (Baseline) + Long_Long_Integer (E.Y_Off);
         Bits   : Unsigned_8;
      begin
         for Row in 0 .. E.H - 1 loop
            for B in 0 .. Stride - 1 loop
               Bits := Pool (E.Offset + Row * Stride + B);
               if Bits /= 0 then
                  for K in 0 .. 7 loop
                     if (Bits and Shift_Right (Unsigned_8'(16#80#), K)) /= 0
                     then
                        declare
                           PX : constant Long_Long_Integer :=
                             Left + Long_Long_Integer (B * 8 + K);
                           PY : constant Long_Long_Integer :=
                             Top + Long_Long_Integer (Row);
                        begin
                           if PX in 0 .. Mono_Frame.Width - 1
                             and then PY in 0 .. Mono_Frame.Height - 1
                           then
                              Mono_Frame.Plot
                                (Fr, Integer (PX), Integer (PY), Black);
                           end if;
                        end;
                     end if;
                  end loop;
               end if;
            end loop;
         end loop;
         Adv := E.Adv;
      end;
   end Draw;

   procedure Draw_Grey
     (Fr       : in out Mono_Frame.Frame;
      Masks    : in out Mono_Frame.Grey_Masks;
      F        : Truetype.Font;
      G        : Natural;
      Size     : Positive;
      Gain     : Positive;
      X        : Integer;
      Baseline : Integer;
      Adv      : out Natural)
   is
      S : Slot_Index;
   begin
      S := Find (F, G, Size, Gain, 1, Grey => True);
      declare
         E      : constant Entry_Type := Table (S);
         Stride : constant Natural := (E.W + 3) / 4;
         Left   : constant Long_Long_Integer :=
           Long_Long_Integer (X) + Long_Long_Integer (E.X_Off);
         Top    : constant Long_Long_Integer :=
           Long_Long_Integer (Baseline) + Long_Long_Integer (E.Y_Off);
         Bits   : Unsigned_8;
         L      : Unsigned_8;
         PX, PY : Integer;
      begin
         for Row in 0 .. E.H - 1 loop
            for B in 0 .. Stride - 1 loop
               Bits := Pool (E.Offset + Row * Stride + B);
               if Bits /= 0 then
                  for K in 0 .. 3 loop
                     L := Shift_Right (Bits, 6 - 2 * K) and 3;
                     if L /= 0 then
                        if Left + Long_Long_Integer (B * 4 + K)
                             in 0 .. Mono_Frame.Width - 1
                          and then Top + Long_Long_Integer (Row)
                             in 0 .. Mono_Frame.Height - 1
                        then
                           PX := Integer (Left + Long_Long_Integer (B * 4 + K));
                           PY := Integer (Top + Long_Long_Integer (Row));
                           --  Overlapping glyphs: the darker level wins.
                           if Mono_Frame.Is_Black (Fr, PX, PY)
                             and then not Mono_Frame.Is_Black (Masks.Grey, PX, PY)
                           then
                              null;   --  already black
                           elsif L = 3 then
                              Mono_Frame.Plot (Fr, PX, PY, True);
                              Mono_Frame.Plot (Masks.Grey, PX, PY, False);
                              Mono_Frame.Plot (Masks.Dark, PX, PY, False);
                           elsif L = 2 or else
                             not Mono_Frame.Is_Black (Masks.Dark, PX, PY)
                           then
                              Mono_Frame.Plot (Fr, PX, PY, True);
                              Mono_Frame.Plot (Masks.Grey, PX, PY, True);
                              Mono_Frame.Plot (Masks.Dark, PX, PY, L = 2);
                           end if;
                        end if;
                     end if;
                  end loop;
               end if;
            end loop;
         end loop;
         Adv := E.Adv;
      end;
   end Draw_Grey;

end Glyph_Cache;
