with Inflate.Raw;

package body Deflate with SPARK_Mode => On is
   procedure Decode
     (Input  : Inflate.Byte_Array;
      Output : in out Inflate.Byte_Array;
      OK     : out Boolean)
   is
      use type Inflate.Status_Type;
      Consumed, Produced : Natural;
      St : Inflate.Status_Type;
   begin
      pragma Warnings
        (GNATprove, Off, """Consumed"" is set by ""Decompress"" but not used*",
         Reason => "ZIP supplies the compressed extent; trailing bytes are allowed");
      Inflate.Raw.Decompress (Input, Output, Consumed, Produced, St);
      pragma Warnings
        (GNATprove, On, """Consumed"" is set by ""Decompress"" but not used*");
      OK := St = Inflate.OK and then Produced = Output'Length;
   end Decode;
end Deflate;
