with Ada.Command_Line;
with Ada.Text_IO; use Ada.Text_IO;
with Interfaces; use Interfaces;
with Mono_Frame;
with Truetype;
with Truetype.Raster;
with Glyph_Cache;
with Cache_Test_Fonts;

procedure Glyph_Cache_Check is
   package TR renames Truetype.Raster;
   use type Mono_Frame.Byte_Array;
   use type Mono_Frame.Grey_Masks;
   F, Small, Other, Fourth, Fifth : Truetype.Font;
   Frame, Expected : Mono_Frame.Frame;
   Masks, Expected_Masks : Mono_Frame.Grey_Masks;
   Cov : TR.Coverage_Array (0 .. 128 * 128 - 1) := (others => 0);
   Ok : Boolean;
   Advance : Natural;

   procedure Open (Font : out Truetype.Font; W, H : Positive) is
   begin
      Truetype.Open (Cache_Test_Fonts.Rectangle (W, H), Font, Ok);
      pragma Assert (Ok and then Truetype.Glyph_Index (Font, 65) = 1);
   end Open;

   --  Oracle operates on coverage pixels, without the cache's packed bytes,
   --  hash table, or pool. It can also build layered grey screens.
   procedure Compare
     (Font : Truetype.Font; Size, Gain, Threshold : Positive;
      Grey : Boolean; X : Integer := 30; Baseline : Integer := 400;
      Black : Boolean := True; Clear : Boolean := True)
   is
      W, H, Adv : Natural;
      XO, YO : Integer;
      PX, PY : Long_Long_Integer;
      C : Unsigned_8;
      Level : Natural;
   begin
      if Clear then
         Mono_Frame.Clear (Frame);
         Mono_Frame.Clear (Expected);
         Mono_Frame.Clear (Masks);
         Mono_Frame.Clear (Expected_Masks);
      end if;
      TR.Render (Font, 1, Size, W, H, XO, YO, Adv, Cov, Ok, Gain => Gain);
      if Ok then
         for Row in 0 .. H - 1 loop
            for Col in 0 .. W - 1 loop
               PX := Long_Long_Integer (X) + Long_Long_Integer (XO + Col);
               PY := Long_Long_Integer (Baseline) + Long_Long_Integer (YO + Row);
               if PX in 0 .. Mono_Frame.Width - 1
                 and then PY in 0 .. Mono_Frame.Height - 1
               then
                  C := Cov (Row * W + Col);
                  if not Grey then
                     if Natural (C) >= Threshold then
                        Mono_Frame.Plot (Expected, Integer (PX), Integer (PY), Black);
                     end if;
                  else
                     Level := (if C < 3 then 0 elsif C < 7 then 1
                               elsif C < 12 then 2 else 3);
                     --  The pixel's previous level, then max(old,new).
                     if Mono_Frame.Is_Black (Expected, Integer (PX), Integer (PY)) then
                        if not Mono_Frame.Is_Black
                          (Expected_Masks.Grey, Integer (PX), Integer (PY))
                        then
                           Level := 3;
                        elsif Mono_Frame.Is_Black
                          (Expected_Masks.Dark, Integer (PX), Integer (PY))
                        then
                           Level := Natural'Max (2, Level);
                        else
                           Level := Natural'Max (1, Level);
                        end if;
                     end if;
                     Mono_Frame.Plot (Expected, Integer (PX), Integer (PY), Level > 0);
                     Mono_Frame.Plot
                       (Expected_Masks.Grey, Integer (PX), Integer (PY), Level in 1 .. 2);
                     Mono_Frame.Plot
                       (Expected_Masks.Dark, Integer (PX), Integer (PY), Level = 2);
                  end if;
               end if;
            end loop;
         end loop;
      end if;
      if Grey then
         Glyph_Cache.Draw_Grey (Frame, Masks, Font, 1, Size, Gain, X, Baseline, Advance);
         pragma Assert (Masks = Expected_Masks);
      else
         Glyph_Cache.Draw (Frame, Font, 1, Size, Gain, Threshold, X, Baseline, Black, Advance);
      end if;
      pragma Assert (Frame = Expected and Advance = Adv);
   end Compare;

   procedure Threshold_Key is
   begin
      Glyph_Cache.Drop;
      Compare (F, 256, 16, 1, Grey => False);
      Compare (F, 256, 16, 16, Grey => False);
      Compare (F, 256, 16, 1, Grey => False);
   end Threshold_Key;

   procedure Packed_Rows is
      W, H, Adv : Natural;
      XO, YO : Integer;
   begin
      Glyph_Cache.Drop;
      TR.Render (F, 1, 256, W, H, XO, YO, Adv, Cov, Ok);
      pragma Assert (Ok and W = 65 and H = 252);
      --  Each is 17*252=4284 bytes, although coverage area/4 is only 4095.
      for Gain in 1 .. 60 loop
         Compare (F, 256, Gain, 1, Grey => True);
      end loop;
      --  60*4284 + 904 leaves 4200 bytes, enough for the old 4096-byte
      --  reservation but too little for the next 4284-byte bitmap.
      Compare (Small, 256, 16, 1, Grey => True);
      Compare (F, 256, 61, 1, Grey => True);
      Compare (Small, 256, 16, 1, Grey => True);
   end Packed_Rows;

   procedure Rendering is
      Empty : Truetype.Font;
   begin
      Glyph_Cache.Drop;
      for Size in 1 .. 64 loop
         Compare (Other, Size, 16, 1, Grey => False);
         Compare (Other, Size, 16, 8, Grey => False);
         Compare (Other, Size, 16, 15, Grey => False);
         Compare (Other, Size, 16, 1, Grey => True);
      end loop;
      for Gain in 1 .. 16 loop
         Compare (Other, 75, Gain, 1, Grey => True);
         Compare (Other, 75, 8, 1, Grey => True, X => 31, Clear => False);
      end loop;
      Compare (Other, 75, 16, 1, Grey => False);
      Compare (Other, 75, 16, 1, Grey => False, Black => False, Clear => False);
      Compare (F, 256, 16, 1, Grey => True);
      Compare (Small, 256, 16, 1, Grey => True);
      Compare (Fourth, 60, 16, 1, Grey => False);
      Compare (Other, 75, 16, 1, Grey => False);
      Compare (Fifth, 60, 16, 1, Grey => False); -- fifth face drops the cache
      Compare (Fourth, 60, 16, 1, Grey => False);
      --  Entry eviction with cheap blank glyphs; no unbounded probing.
      for G in 2 .. 1800 loop
         Glyph_Cache.Draw (Frame, F, G, 16, 16, 8, 0, 0, True, Advance);
      end loop;
      Compare (F, 256, 16, 1, Grey => True);
      Compare (Empty, Positive'Last, Positive'Last, 1, Grey => False);
   end Rendering;

   procedure Coordinates is
   begin
      --  The public coordinates are unrestricted integers, including both
      --  ends and glyphs intersecting each of the frame's clipping edges.
      for Grey in Boolean loop
         Compare (Other, 75, 16, 1, Grey, X => Integer'First);
         Compare (Other, 75, 16, 1, Grey, X => Integer'Last);
         Compare (Other, 75, 16, 1, Grey, Baseline => Integer'First);
         Compare (Other, 75, 16, 1, Grey, Baseline => Integer'Last);
         Compare (Other, 75, 16, 1, Grey, X => -5, Baseline => 5);
         Compare (Other, 75, 16, 1, Grey, X => 475, Baseline => 805);
      end loop;
   end Coordinates;
begin
   Open (F, 65, 252);
   Open (Small, 16, 226);
   Open (Other, 183, 199);
   Open (Fourth, 37, 41);
   Open (Fifth, 42, 35);
   declare
      Mode : constant String :=
        (if Ada.Command_Line.Argument_Count = 0 then "all"
         else Ada.Command_Line.Argument (1));
   begin
      if Mode = "all" or Mode = "threshold" then Threshold_Key; end if;
      if Mode = "all" or Mode = "padding" then Packed_Rows; end if;
      if Mode = "all" or Mode = "render" then Rendering; end if;
      if Mode = "all" or Mode = "coordinates" then Coordinates; end if;
      pragma Assert (Mode in "all" | "threshold" | "padding" | "render" | "coordinates");
   end;
   Put_Line ("glyph cache checks passed");
end Glyph_Cache_Check;
