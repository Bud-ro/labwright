package Lw.Png with
  Always_Terminates
is

   Signature : constant Bytes := [16#89#, 16#50#, 16#4e#, 16#47#, 16#0d#, 16#0a#, 16#1a#, 16#0a#];

   function Is_Png (File : Bytes) return Boolean is
     (File'Length >= Signature'Length and then (for all I in Signature'Range => File (I) = Signature (I)));

   procedure Embedded (File : Bytes; Found : out Boolean; Start : out Big; Len : out Big) with
     Post => (if Found then Fits (File'Length, Start, Len));

end Lw.Png;
