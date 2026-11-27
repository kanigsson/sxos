with Interfaces; use Interfaces;

package body Image_Draw
  with SPARK_Mode => On
is
   Max_Dim : constant := 2**14;

   procedure Header
     (Data   : Bytes.Byte_Array;
      W, H   : out Natural;
      Pixels : out Natural;
      Ok     : out Boolean)
   is
      P      : Natural := Data'First;
      Maxval : Natural := 0;

      function Is_White (B : Unsigned_8) return Boolean is
        (B = 32 or else B = 9 or else B = 10 or else B = 13);

      --  Skip white space and comments, then read a number of at most five
      --  digits.  Good is False when there is none.
      procedure Number (N : out Natural; Good : out Boolean) is
         Digits_Read : Natural := 0;
      begin
         N := 0;
         Good := False;
         while P <= Data'Last loop
            pragma Loop_Variant (Increases => P);
            if Is_White (Data (P)) then
               exit when P = Natural'Last;
               P := P + 1;
            elsif Data (P) = Character'Pos ('#') then
               while P <= Data'Last and then Data (P) /= 10 loop
                  pragma Loop_Variant (Increases => P);
                  exit when P = Natural'Last;
                  P := P + 1;
               end loop;
               exit when P > Data'Last or else P = Natural'Last;
            else
               exit;
            end if;
         end loop;
         while P <= Data'Last
           and then Data (P) in Character'Pos ('0') .. Character'Pos ('9')
           and then Digits_Read < 5
         loop
            pragma Loop_Variant (Increases => P);
            pragma Loop_Invariant (N < 10**Digits_Read);
            N := N * 10 + Natural (Data (P) - Character'Pos ('0'));
            Digits_Read := Digits_Read + 1;
            exit when P = Natural'Last;
            P := P + 1;
         end loop;
         Good := Digits_Read > 0;
      end Number;

      Good : Boolean;
   begin
      W := 0;
      H := 0;
      Pixels := 0;
      Ok := False;
      if Data'Length < 8 or else Data'Last >= Natural'Last - 1
        or else Data (Data'First) /= Character'Pos ('P')
        or else Data (Data'First + 1) /= Character'Pos ('5')
      then
         return;
      end if;
      P := Data'First + 2;
      Number (W, Good);
      if not Good then
         return;
      end if;
      Number (H, Good);
      if not Good then
         return;
      end if;
      Number (Maxval, Good);
      if not Good or else Maxval not in 1 .. 255
        or else W not in 1 .. Max_Dim or else H not in 1 .. Max_Dim
        or else P > Data'Last or else not Is_White (Data (P))
      then
         return;
      end if;
      --  One white space character ends the header.
      Pixels := P + 1;
      Ok := Data'Last >= Pixels and then Data'Last - Pixels + 1 >= W * H;
   end Header;

   procedure Draw
     (Fr     : in out Mono_Frame.Frame;
      Masks  : in out Mono_Frame.Grey_Masks;
      Grey   : Boolean;
      Data   : Bytes.Byte_Array;
      Left, Width, Top, Max_H : Natural;
      Ok     : out Boolean)
   is
      W, H, Pixels : Natural;
      Cols, Rows   : Natural;
      X0           : Integer;
      --  Each pixel's dithering error, times 16, for this row and the next.
      type Error_Row is array (-1 .. Mono_Frame.Width) of Integer;
      Cur, Nxt     : Error_Row := (others => 0);
      Ink, Want    : Integer;
      Level        : Natural;
      Err          : Integer;
   begin
      Header (Data, W, H, Pixels, Ok);
      if not Ok then
         return;
      end if;
      Cols := Natural'Min (W, Mono_Frame.Width);
      Rows := Natural'Min (H, Max_H);
      X0 := Left + (if Width > W then (Width - W) / 2 else 0);
      for Y in 0 .. Rows - 1 loop
         Nxt := (others => 0);
         for X in 0 .. Cols - 1 loop
            --  Darkness 0 (white) .. 255 (black), with the error owed.
            Ink := 255 - Natural (Data (Pixels + Y * W + X))
              + Cur (X) / 16;
            Ink := Integer'Max (-255, Integer'Min (510, Ink));
            if Grey then
               Level := Natural (Integer'Max (0, Integer'Min (3, (Ink + 42) / 85)));
               Want := Level * 85;
            else
               Level := (if Ink >= 128 then 3 else 0);
               Want := Level * 85;
            end if;
            Err := (Ink - Want) * 16;
            if X + 1 < Cols then
               Cur (X + 1) := Cur (X + 1) + Err * 7 / 16;
            end if;
            Nxt (X - 1) := Nxt (X - 1) + Err * 3 / 16;
            Nxt (X) := Nxt (X) + Err * 5 / 16;
            Nxt (X + 1) := Nxt (X + 1) + Err / 16;
            if Level > 0 then
               declare
                  PX : constant Integer := X0 + X;
                  PY : constant Integer := Top + Y;
               begin
                  Mono_Frame.Plot (Fr, PX, PY, True);
                  if Level < 3 then
                     Mono_Frame.Plot (Masks.Grey, PX, PY, True);
                     Mono_Frame.Plot (Masks.Dark, PX, PY, Level = 2);
                  end if;
               end;
            end if;
         end loop;
         Cur := Nxt;
      end loop;
   end Draw;

end Image_Draw;
