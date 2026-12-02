with Lw.Heaps;

package Lw.Images.Reader with
  Pure,
  Always_Terminates
is

   procedure Decode
     (File         : Bytes;
      S            : in out Store;
      Cell_Count   : out Offset;
      Pool         : in out Bytes;
      Byte_Count   : out Offset;
      Order        : in out Words;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Kids         : in out Store;
      Counts       : in out Heaps.Tally;
      Gate         : Boolean;
      Root         : out Position;
      Ok           : out Boolean)
   with Post => Cell_Count <= S'Length and then Byte_Count <= Pool'Length and then (if Ok then Root < Cell_Count);

   procedure Parse
     (File         : Bytes;
      S            : in out Store;
      Cell_Count   : out Offset;
      Pool         : in out Bytes;
      Byte_Count   : out Offset;
      Order        : in out Words;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Kids         : in out Store;
      Counts       : in out Heaps.Tally;
      Scratch      : in out Bytes;
      Root         : out Position;
      Result       : out Status)
   with
     Pre  => Scratch'Length = File'Length,
     Post =>
       Cell_Count <= S'Length
       and then Byte_Count <= Pool'Length
       and then
         (if Result = Ok
          then
            Root < Cell_Count
            and then Image_Encodes (S (0 .. Cell_Count - 1), Pool (0 .. Byte_Count - 1), Root, File)
            and then Sec_Rels'Length >= Section_Count (S (0 .. Cell_Count - 1), Root)
            and then Name_Offsets'Length >= Section_Count (S (0 .. Cell_Count - 1), Root));

end Lw.Images.Reader;
