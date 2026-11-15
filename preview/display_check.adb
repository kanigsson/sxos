with Ada.Assertions;
with Ada.Text_IO; use Ada.Text_IO;
with Interfaces; use Interfaces;
with Mono_Frame;
with Display_IO;
with Display_Model; use Display_Model;
with X4_Display;

procedure Display_Check is
   F : Mono_Frame.Frame;
   M : Mono_Frame.Grey_Masks;

   function Find (C : Byte; N : Positive := 1) return Positive is
      Seen : Natural := 0;
   begin
      for E in 1 .. Display_Model.Count loop
         if Code (E) = C then
            Seen := Seen + 1;
            if Seen = N then
               return E;
            end if;
         end if;
      end loop;
      raise Program_Error with "missing command" & C'Image & N'Image;
   end Find;

   function Occurrences (C : Byte) return Natural is
      N : Natural := 0;
   begin
      for E in 1 .. Display_Model.Count loop
         if Code (E) = C then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Occurrences;

   type Plane_Kind is (Normal, Inverse, White, Grey_Low, Grey_High);
   procedure Check_Plane (E : Positive; Kind : Plane_Kind) is
      Expected : Byte;
      Set_Bit : Boolean;
   begin
      pragma Assert (Length (E) = 60_000);
      pragma Assert (Selections (E) = 1);
      for I in 0 .. 11_999 loop
         pragma Assert (Element (E, I) = 255);
      end loop;
      for I in F'Range loop
         case Kind is
            when Normal => Expected := F (I);
            when Inverse => Expected := not F (I);
            when White => Expected := 255;
            when Grey_Low | Grey_High =>
               --  Independent per-pixel truth table: white 00, black 11,
               --  dark 01, light 10 (low plane first).
               Expected := 0;
               for B in 0 .. 7 loop
                  if (F (I) and Shift_Left (Byte'(1), B)) /= 0 then
                     Set_Bit := False;
                  elsif (M.Grey (I) and Shift_Left (Byte'(1), B)) /= 0 then
                     Set_Bit := True;
                  elsif (M.Dark (I) and Shift_Left (Byte'(1), B)) = 0 then
                     Set_Bit := Kind = Grey_High;
                  else
                     Set_Bit := Kind = Grey_Low;
                  end if;
                  if Set_Bit then
                     Expected := Expected or Shift_Left (Byte'(1), B);
                  end if;
               end loop;
         end case;
         pragma Assert (Element (E, 12_000 + I) = Expected);
      end loop;
   end Check_Plane;

   procedure Check_Fast is
   begin
      pragma Assert (Occurrences (16#90#) = 1);
      pragma Assert (Occurrences (16#04#) = 0);
      pragma Assert (Occurrences (16#10#) = 1);
      pragma Assert (Element (Find (16#E5#), 0) = 16#5A#);
      Check_Plane (Find (16#13#), Normal);
      Check_Plane (Find (16#10#), Normal);
      pragma Assert (Find (16#13#) < Find (16#12#));
      pragma Assert (Find (16#12#) < Find (16#10#));
      declare
         Window : constant Mono_Frame.Byte_Array :=
           (0, 0, 3, 31, 0, 120, 2, 87, 1); -- x=0..799, gates=120..599
         E : constant Positive := Find (16#90#);
      begin
         pragma Assert (Length (E) = Window'Length);
         for I in Window'Range loop
            pragma Assert (Element (E, I - Window'First) = Window (I));
         end loop;
      end;
      pragma Assert (not Display_IO.Selected);
   end Check_Fast;
begin
   --  The trusted host body must enforce the same API boundary as hardware.
   pragma Assert (not Display_IO.Initialized and not Display_IO.Selected);
   declare
      Rejected : Boolean := False;
   begin
      begin
         Display_IO.Command (0);
      exception
         when Ada.Assertions.Assertion_Error => Rejected := True;
      end;
      pragma Assert (Rejected);
   end;
   for I in F'Range loop
      F (I) := Byte (I mod 256);
      --  Valid masks: marks only on black pixels, dark a subset of grey.
      M.Grey (I) := F (I) or 16#55#;
      M.Dark (I) := M.Grey (I) or 16#33#;
   end loop;
   Set_Variant (16#68#);
   X4_Display.Initialize;
   pragma Assert (Length (Find (16#61#)) = 4);
   Display_IO.Command (16#13#);
   Display_IO.Begin_Data;
   for Bad_Call in 1 .. 4 loop
      declare
         Rejected : Boolean := False;
      begin
         begin
            case Bad_Call is
               when 1 => Display_IO.Send_Selected (F (1 .. 0));
               when 2 => Display_IO.Send_Selected (F (0 .. 4095));
               when 3 => Display_IO.Command (0);
               when 4 => Display_IO.Begin_Data;
               when others => null;
            end case;
         exception
            when Ada.Assertions.Assertion_Error => Rejected := True;
         end;
         pragma Assert (Rejected and Display_IO.Selected);
      end;
   end loop;
   Display_IO.End_Data;
   Clear;
   X4_Display.Show (F);
   Check_Plane (Find (16#13#), Normal);
   Check_Plane (Find (16#10#), White);
   Check_Plane (Find (16#10#, 2), Normal);
   pragma Assert (Find (16#13#) < Find (16#12#));
   pragma Assert (Find (16#10#) < Find (16#12#));
   pragma Assert (Find (16#12#) < Find (16#10#, 2));
   pragma Assert (Occurrences (16#90#) = 0);
   pragma Assert (Occurrences (16#04#) = 1);
   pragma Assert (Element (Find (16#E5#), 0) = 16#1E#);
   for I in 1 .. X4_Display.Fast_Updates_Per_Clean loop
      Clear;
      X4_Display.Show (F);
      Check_Fast;
   end loop;
   Clear;
   X4_Display.Show (F);
   Check_Plane (Find (16#10#), Inverse);
   pragma Assert (Occurrences (16#90#) = 0);
   Clear;
   X4_Display.Show (F, X4_Display.Clean);
   Check_Plane (Find (16#10#), Inverse);
   Clear;
   X4_Display.Show_Grey (F, M);
   Check_Plane (Find (16#10#, 2), Grey_Low);
   Check_Plane (Find (16#13#, 2), Grey_High);
   Check_Plane (Find (16#10#, 3), Normal);
   Check_Plane (Find (16#13#, 3), Normal);
   pragma Assert (Occurrences (16#12#) = 2);
   pragma Assert (Find (16#10#, 2) < Find (16#12#, 2));
   pragma Assert (Find (16#13#, 2) < Find (16#12#, 2));
   pragma Assert (Find (16#12#, 2) < Find (16#10#, 3));
   pragma Assert (Find (16#12#, 2) < Find (16#13#, 3));
   pragma Assert (Length (Find (16#20#)) = 49);
   Clear;
   X4_Display.Show (F);
   pragma Assert (Length (Find (16#20#)) = 42);
   pragma Assert (Occurrences (16#12#) = 1);
   Check_Plane (Find (16#13#), Normal);
   Clear;
   X4_Display.Show (F);
   Check_Fast;
   Clear;
   X4_Display.Show_Grey (F, M);
   pragma Assert (Length (Find (16#20#)) = 42);
   pragma Assert (Length (Find (16#20#, 2)) = 49);
   Clear;
   X4_Display.Sleep;
   pragma Assert (Occurrences (16#02#) = 1);
   pragma Assert (Element (Find (16#07#), 0) = 16#A5#);
   Clear;
   X4_Display.Initialize;
   Clear;
   X4_Display.Show (F);
   Check_Plane (Find (16#10#), White);
   pragma Assert (Occurrences (16#04#) = 1);

   for Variant of Mono_Frame.Byte_Array'(16#FF#, 16#02#, 16#03#) loop
      Set_Variant (Variant);
      Clear;
      X4_Display.Initialize;
      pragma Assert (Element (Find (16#01#), 0) = 16#DF#);
      Clear;
      X4_Display.Show_Grey (F, M);
      declare
         E : constant Positive := Find (16#24#);
      begin
         pragma Assert (Length (E) = F'Length);
         pragma Assert (Selections (E) = 12);
         for I in F'Range loop
            pragma Assert (Element (E, I) = F (I));
         end loop;
      end;
      pragma Assert (Element (Find (16#22#), 0) = 16#F7#);
      Clear;
      X4_Display.Sleep;
      pragma Assert (Element (Find (16#10#), 0) = 1);
      pragma Assert (not Display_IO.Selected);
   end loop;
   Put_Line ("display checks passed");
end Display_Check;
