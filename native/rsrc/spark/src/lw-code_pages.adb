with Lw.Code_Page_Stream; use Lw.Code_Page_Stream;

package body Lw.Code_Pages is

   Alphabet : constant String := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

   Sextet_Base : constant := Alphabet'Length;

   Group_Chars : constant := 4;

   Group_Bytes : constant := 3;

   function Sextet (C : Character) return U32 with
     Post => Sextet'Result < Sextet_Base
   is
   begin
      for K in Alphabet'Range loop
         if Alphabet (K) = C then
            return U32 (K - Alphabet'First);
         end if;
      end loop;
      return 0;
   end Sextet;

   function Byte_Of (Group : U32; K : Natural) return U8 is
     (case K is
        when 0      => U8 (Group / U8_Modulus ** 2 mod U8_Modulus),
        when 1      => U8 (Group / U8_Modulus mod U8_Modulus),
        when others => U8 (Group mod U8_Modulus));

   procedure Decode (Into : out Byte_Array; Ok : out Boolean) is
      At_Byte : Length := 0;
      First   : Positive;
      Group   : U32;
   begin
      Into := [others => 0];
      for G in 0 .. Chars / Group_Chars - 1 loop
         pragma Loop_Invariant (At_Byte <= Into'Length);
         First := 1 + G * Group_Chars;
         Group := ((Sextet (Char_At (First)) * Sextet_Base + Sextet (Char_At (First + 1))) * Sextet_Base
                   + Sextet (Char_At (First + 2))) * Sextet_Base + Sextet (Char_At (First + 3));
         for K in 0 .. Group_Bytes - 1 loop
            pragma Loop_Invariant (At_Byte <= Into'Length);
            if At_Byte < Into'Length then
               Into (At_Byte) := Byte_Of (Group, K);
               At_Byte := At_Byte + 1;
            end if;
         end loop;
      end loop;
      Ok := At_Byte = Into'Length;
   end Decode;

   procedure Unplane (Planes : Byte_Array; Into : out Page_Table) is
      Last : U16 := 0;
   begin
      for K in Into'Range loop
         Last := Last + U16 (Planes (K)) + U16 (Planes (Word_Count + K)) * U8_Modulus;
         Into (K) := Last;
      end loop;
   end Unplane;

end Lw.Code_Pages;
