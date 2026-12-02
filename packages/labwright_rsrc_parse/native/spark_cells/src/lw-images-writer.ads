package Lw.Images.Writer with
  Pure,
  Always_Terminates
is

   procedure Emit
     (S            : Store;
      Pool         : Bytes;
      R            : Position;
      B            : in out Bytes;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Result       : out Status)
   with
     Post =>
       (if Result = Ok
        then
          Image_Encodes (S, Pool, R, B)
          and then Sec_Rels'Length >= Section_Count (S, R)
          and then Name_Offsets'Length >= Section_Count (S, R))
       and then
         (if Well_Formed (S, Pool, R)
            and then B'Length = Image_End (S, R)
            and then Sec_Rels'Length >= Section_Count (S, R)
            and then Name_Offsets'Length >= Section_Count (S, R)
          then Result = Ok);

end Lw.Images.Writer;
