package Lw.Code_Page_Stream with
  Pure,
  Always_Terminates
is

   Chars : constant := 69940;

   function Char_At (K : Positive) return Character with
     Pre => K <= Chars;

end Lw.Code_Page_Stream;
