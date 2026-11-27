with Interfaces; use Interfaces;

with Lockup.Bits;

package body Lockup
  with SPARK_Mode => On
is
   function Width return Positive is (Bits.Width);
   function Height return Positive is (Bits.Height);

   procedure Draw (Fr : in out Mono_Frame.Frame; X, Y : Integer) is
   begin
      for Row in 0 .. Bits.Height - 1 loop
         for Col in 0 .. Bits.Width - 1 loop
            if (Bits.Data (Row * Bits.Row_Bytes + Col / 8)
                and Shift_Right (Unsigned_8'(16#80#), Col mod 8)) /= 0
            then
               Mono_Frame.Plot (Fr, X + Col, Y + Row, Black => True);
            end if;
         end loop;
      end loop;
   end Draw;

   procedure Draw_Centred (Fr : in out Mono_Frame.Frame; Y_Centre : Integer)
   is
   begin
      Draw (Fr, (Mono_Frame.Width - Bits.Width) / 2,
            Y_Centre - Bits.Height / 2);
   end Draw_Centred;

   procedure Splash (Fr : out Mono_Frame.Frame) is
   begin
      Mono_Frame.Clear (Fr);
      Draw_Centred (Fr, Mono_Frame.Height / 2 - 40);
   end Splash;
end Lockup;
