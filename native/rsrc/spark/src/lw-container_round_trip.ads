with Lw.Rows;                use Lw.Rows;
with Lw.Container_Spec;      use Lw.Container_Spec;
with Lw.Container_Extended;  use Lw.Container_Extended;

package Lw.Container_Round_Trip with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Round_Trip
     (File       : Rows.File_Row;
      Sections   : Section_Table;
      Read_Devs  : Deviation_Table;
      Read_Pool  : Bytes;
      Read_Files : File_Devs;
      Read_Gap   : Words;
      Read_W8    : Words;
      Read_W16   : Words;
      Read_Order : Words;
      Read_Names : Words;
      Read_Runs  : Words;
      Read_Rels  : Words;
      Stored_Len : Words;
      Read_Off   : Words;
      Read_Frame : Frame;
      Stored_At  : Words;
      X          : Bytes;
      Devs       : Deviation_Table;
      Pool       : Bytes;
      Files      : File_Devs;
      Gap        : Words;
      W8         : Words;
      W16        : Words;
      Order      : Words;
      By_Name    : Words;
      Firsts     : Words;
      Sec_Rels   : Words;
      Payloads   : Words;
      Off        : Words;
      F          : Frame;
      Y          : Bytes)
   with
     Pre  => Container_Encodes
               (File, Sections, Read_Devs, Read_Pool, Read_Files, Read_Gap, Read_W8, Read_W16, Read_Order, Read_Names,
                Read_Runs, Read_Rels, Stored_Len, Read_Off, Read_Frame, X)
       and then Bodies_At (Sections, Read_Rels, Stored_Len, X, Stored_At, X)
       and then Container_Encodes
                  (File, Sections, Devs, Pool, Files, Gap, W8, W16, Order, By_Name, Firsts, Sec_Rels, Payloads, Off, F,
                   Y)
       and then Extends (Read_Devs, Read_Pool, Devs, Pool)
       and then (for all R in Sections'Range => Payloads (R) = Stored_Len (R))
       and then Bodies_At (Sections, Sec_Rels, Payloads, X, Stored_At, Y),
     Post => Y = X;

end Lw.Container_Round_Trip;
