package Lw.Png with
  Always_Terminates
is

   Signature : constant Bytes := [16#89#, 16#50#, 16#4e#, 16#47#, 16#0d#, 16#0a#, 16#1a#, 16#0a#];

   function Is_Png (File : Bytes) return Boolean is
     (File'Length >= Signature'Length and then (for all I in Signature'Range => File (I) = Signature (I)));

   type Outcome is (Found, Refused, No_File);

   Outcome_Codes : constant array (Outcome) of U32 := [Found => 1, Refused => 2, No_File => 3];

   procedure Embedded (File : Bytes; Result : out Outcome; Start : out Big; Len : out Big) with
     Post => (if Result = Found then Fits (File'Length, Start, Len));

end Lw.Png;
